#!/usr/bin/env bash
#
# 비밀값 커밋 직전 점검 (PreToolUse hook — Bash의 git 명령 중 git commit)
# - Claude가 git commit을 실행하기 직전에, 커밋되지 않은 변경에 토큰·비밀번호·API 키 같은 비밀값이 있는지
#   gitleaks로 검사한다. 발견하면 커밋을 막는다(deny).
# - 고칠 때까지 매번 막는다. ADR·FSD 훅과 달리 "이미 점검함" 기록을 남기지 않는다.
#   비밀값은 사람이 확인했다고 괜찮아지는 게 아니라, 지우거나 예외로 등록해야 해결되기 때문이다.
# - 막을 때 비밀값 자체는 메시지에 넣지 않는다(--redact). 훅 메시지는 Claude 대화에 들어가 서버로 보내지기 때문이다.
#   메시지에는 "파일:줄 (규칙 이름)"만, 파일·줄 순으로 정렬해 앞 5개까지 담는다(막힐 때마다 같은 순서로 보이게).
# - 검사 범위: 이번 커밋에 들어갈지와 상관없이 "스테이지된 것 + 커밋 안 된 변경 전체(새 파일 포함, .gitignore 제외)"를 본다.
#   `git add … && git commit`, `git commit -a`, 경로를 지정한 커밋처럼 커밋하면서 스테이지하는 경우를 놓치지 않기 위함이다.
#   대가로 이번 커밋에 안 들어가는 파일의 비밀값 때문에도 막힌다(공개 저장소라 덜 막는 것보다 낫다 — 2026-12-29 사용자 결정).
#   방법: 두 번 검사해 합친다.
#     1) 실제 스테이지 — 스테이지한 뒤 작업 폴더에서만 지운 비밀값은 스테이지에만 남아 그대로 커밋되므로 따로 본다.
#     2) 임시 스테이지 — 실제 스테이지(index)를 임시 파일로 복사해 거기에 `git add -A`를 한 것. 커밋 안 된 변경 전체가 담긴다.
#   실제 스테이지는 건드리지 않는다. 한 번에 검사하므로 새 파일이 많아도 빠르고, 저장소의 .gitleaks.toml 예외도 그대로 적용된다.
#   부작용: 새 파일 내용이 커밋 시도마다 그 크기만큼 .git/objects에 남는다. 어디에도 연결되지 않은 객체라 git의 자동 정리(gc) 때
#   (기본 2주 뒤) 지워진다. .gitignore에 빠진 큰 파일이 자꾸 바뀌는 저장소면 .git이 커질 수 있다.
# - gitleaks·jq가 없거나, 검사가 실패·시간 초과(각 25초)되거나, 커밋할 저장소 경로를 확인하지 못하면 막지 않고 통과시키되
#   사용자에게 경고 한 줄을 보여준다(systemMessage). 이 설정을 받은 다른 컴퓨터에서 모든 커밋이 막히지 않게 하기 위함이다
#   (2026-12-29 사용자 결정). 훅 전체 제한 시간은 settings.json에서 60초다.
# - 가짜 예시값처럼 통과시켜야 하는 값은 사용자 승인을 받은 뒤 그 줄에 `gitleaks:allow` 주석을 붙이거나
#   저장소의 .gitleaksignore에 등록한다(gitleaks 기본 기능).
# - 생긴 계기: ~/.claude는 공개 저장소이고, 예전 저장소는 첫 커밋에 회사 토큰이 평문으로 들어가 통째로 지워야 했다.
#   그때 토큰은 추적 대상 파일(settings.json) "안에" 있어서, 파일 이름만 보는 민감 파일 검사로는 잡을 수 없었다.
#
# 등록: ~/.claude/settings.json 의 PreToolUse에 한 번만 등록한다(프로젝트별 등록 불필요).
#     { "matcher": "Bash", "hooks": [
#         { "type": "command", "if": "Bash(git *)", "command": "~/.claude/hooks/secret-check.sh" } ] }
#   "if"를 `Bash(git commit *)`로 좁히면 `git -C <경로> commit`에서 훅이 아예 돌지 않는다(2026-12-29 실측).
#   그래서 git 명령 전체에서 돌게 하고, 아래에서 git commit인지 다시 확인한다.
# 한계: Claude가 실행하는 커밋만 검사한다. 사용자가 터미널에서 직접 하는 커밋, `cd <경로> && git commit`처럼
#   다른 폴더로 옮겨 가서 하는 커밋, `--git-dir=`로 저장소를 바꾸는 커밋은 cwd 기준으로 검사한다.

input=$(cat)

# jq가 없으면 아래에서 아무것도 읽지 못하고 조용히 통과하게 된다. 커밋 명령처럼 보이면 고정 문구로 경고만 낸다.
if ! command -v jq >/dev/null 2>&1; then
  case "$input" in
    *commit*) printf '%s\n' '{"systemMessage":"⚠️ jq가 없어 커밋 직전 비밀값 검사를 건너뛰었습니다. (설치: brew install jq)"}' ;;
  esac
  exit 0
fi

warn() {
  jq -n --arg m "$1" '{systemMessage:$m}'
  exit 0
}

command=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)

# git commit인지 판별하고, 커밋을 실행하는 바로 그 git의 옵션(-c 값, -C 경로, --옵션)만 꺼낸다.
# 같은 명령 안의 다른 명령(앞의 git add, grep -C 등)이나 -c 값 속 "commit" 글자는 보지 않는다.
# 옵션 값은 따옴표("…", '…')로 감싸 공백을 담을 수 있다.
q_val='("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:]]+)'
commit_re='(^|[^[:alnum:]_-])git(([[:space:]]+(-[cC][[:space:]]+'"$q_val"'|--[^[:space:]]+))*)[[:space:]]+commit([[:space:]]|$)'
[[ "$command" =~ $commit_re ]] || exit 0
git_opts="${BASH_REMATCH[2]}"

# 기준 폴더: 훅 입력의 cwd(worktree에서 작업 중이면 그 worktree) → 없으면 프로젝트 폴더. -C가 있으면 아래에서 그 경로로 옮긴다.
work_dir=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
work_dir="${work_dir:-${CLAUDE_PROJECT_DIR:-$PWD}}"
cd "$work_dir" 2>/dev/null || exit 0

# `git -C <경로> commit`이면 그 경로가 커밋 대상 저장소다. -C가 여러 번이면 git처럼 앞 경로에 이어 붙인다.
opt_re='^[[:space:]]+(-([cC])[[:space:]]+'"$q_val"'|--[^[:space:]]+)'
while [[ "$git_opts" =~ $opt_re ]]; do
  flag="${BASH_REMATCH[2]}"
  c_path="${BASH_REMATCH[3]}"
  git_opts="${git_opts:${#BASH_REMATCH[0]}}"
  [ "$flag" = "C" ] || continue
  c_path="${c_path#[\"\']}"; c_path="${c_path%[\"\']}"
  [[ "$c_path" == "~"* ]] && c_path="$HOME${c_path#\~}"
  cd "$c_path" 2>/dev/null || warn "⚠️ 커밋할 저장소 경로(-C $c_path)를 확인하지 못해 비밀값 검사를 건너뛰었습니다."
done

repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$repo_root" || exit 0

# gitleaks 찾기: PATH에 없을 수 있어(앱에서 Claude Code를 띄운 경우 등) Homebrew 기본 위치도 본다.
gitleaks_bin=$(command -v gitleaks 2>/dev/null)
for candidate in /opt/homebrew/bin/gitleaks /usr/local/bin/gitleaks; do
  [ -n "$gitleaks_bin" ] && break
  [ -x "$candidate" ] && gitleaks_bin="$candidate"
done
if [ -z "$gitleaks_bin" ]; then
  warn "⚠️ gitleaks가 설치돼 있지 않아 커밋 직전 비밀값 검사를 건너뛰었습니다. (설치: brew install gitleaks)"
fi

# 임시 스테이지 만들기. 빈 파일은 git이 망가진 index로 보고 거부하므로, 파일을 만들지 않은 경로만 정한다.
tmp_dir=$(mktemp -d 2>/dev/null) || warn "⚠️ 임시 폴더를 만들지 못해 비밀값 검사를 건너뛰었습니다."
trap 'rm -rf "$tmp_dir"' EXIT
tmp_index="$tmp_dir/index"
real_index=$(git rev-parse --git-path index 2>/dev/null)
[ -f "$real_index" ] && cp "$real_index" "$tmp_index"
if ! GIT_INDEX_FILE="$tmp_index" git add -A 2>/dev/null; then
  warn "⚠️ 검사할 변경을 모으지 못해(git add 실패) 비밀값 검사를 건너뛰었습니다."
fi

# 비밀값을 찾았을 때의 종료 코드. 기본값 1은 실행 오류와 구분되지 않아 따로 정한다.
LEAK_EXIT=3
reports=""
leak_found=0
scan_error=0
# 검사 1회. $1이 있으면 그 파일을 스테이지로 쓴다(없으면 실제 스테이지).
scan() {
  local out status
  out=$(env ${1:+GIT_INDEX_FILE="$1"} "$gitleaks_bin" git --pre-commit --staged . \
    --no-banner --log-level error --redact --timeout 25 \
    --exit-code "$LEAK_EXIT" --report-format json --report-path - 2>/dev/null)
  status=$?
  if [ "$status" -eq "$LEAK_EXIT" ]; then
    leak_found=1
    reports="$reports$out"
  elif [ "$status" -ne 0 ]; then
    scan_error=1
  fi
}
scan ""
scan "$tmp_index"

if [ "$leak_found" -eq 0 ]; then
  [ "$scan_error" -eq 1 ] && warn "⚠️ gitleaks 실행 중 오류(또는 시간 초과)가 나서 비밀값 검사를 끝까지 하지 못했습니다. 커밋은 그대로 진행합니다."
  exit 0
fi

# 여기부터는 비밀값을 찾은 경우다. 두 검사 결과를 합쳐 같은 항목은 하나로 만든다.
# 결과를 읽지 못하면 조용히 넘어가지 않고 경고한다.
merged=$(printf '%s' "$reports" | jq -s 'add // [] | unique_by([.File, .StartLine, .RuleID]) | sort_by(.File, .StartLine)' 2>/dev/null)
if ! count=$(printf '%s' "$merged" | jq 'length' 2>/dev/null) || [ "${count:-0}" -eq 0 ]; then
  warn "⚠️ gitleaks가 비밀값을 찾았다고 했지만 결과를 읽지 못했습니다. 커밋 전에 직접 확인해 주세요."
fi
findings=$(printf '%s' "$merged" | jq -r '.[:5][] | "- \(.File):\(.StartLine) (\(.RuleID))"' 2>/dev/null)
if [ "$count" -gt 5 ]; then
  findings="$findings"$'\n'"- 외 $((count - 5))개"
fi

reason=$(printf '비밀값 검사(gitleaks)가 커밋 안 된 변경에서 비밀값으로 보이는 값 %s개를 찾아 커밋을 멈췄습니다 (값은 가림):\n%s\n\n이 목록을 사용자에게 그대로 보여주고 어떻게 할지 물으세요. 진짜 비밀값이면 지우거나 환경 변수로 옮긴 뒤 다시 커밋합니다(스테이지에도 남아 있으면 다시 git add). 가짜 예시값이면 사용자 승인을 받은 뒤 그 줄에 gitleaks:allow 주석을 붙이거나 .gitleaksignore에 등록합니다. 이번 커밋에 넣지 않을 파일이어도 검사 대상입니다.' "$count" "$findings")
jq -n --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"deny", permissionDecisionReason:$r}}'
exit 0
