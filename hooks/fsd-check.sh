#!/usr/bin/env bash
#
# FSD 아키텍처 커밋 직전 점검 (PreToolUse hook — Bash의 git commit)
# - Claude가 git commit을 실행하기 직전에, 이번에 커밋할 src의 ts/tsx 파일이 FSD를 지키는지 점검한다.
#   1) eslint-plugin-boundaries가 설정돼 있으면 의존 방향 위반(결정적)을 먼저 검사하고,
#   2) 위반이 없으면 린트가 못 잡는 FSD 측면을 Claude가 재검토하도록 커밋을 한 번 막는다(deny).
#      점검이 끝나면 Claude가 같은 커밋을 다시 실행한다.
# - 예전에는 Stop 훅(답변을 마칠 때마다)이었다. 커밋하지 않은 변경이 남아 있는 동안 답변마다 끼어들어
#   사용자 질문을 덮는 문제가 있어, 2026-12-29에 커밋 직전으로 옮겼다.
#   커밋할 파일만 보므로, 같은 프로젝트에서 다른 세션이 고치는 파일 때문에 붙잡히지 않는다
#   (그래서 예전의 "대화 기록에서 이 세션이 고친 파일만 고르기" 거름망은 뺐다).
# - 이미 점검한 내용이면 통과한다. 점검할 때 "파일 경로 + 내용 지문(blob 해시)"을 세션별로
#   ~/.claude/state/fsd-check/<세션> 에 적어 두고, 커밋하려는 파일이 전부 거기 있으면 다시 묻지 않는다.
#   첫 점검 때 커밋 안 된 src 변경 전체를 함께 기록하므로, 커밋을 여러 개로 나눠도 한 번만 묻는다.
#   7일 지난 기록은 자동으로 지운다.
#
# 등록: ~/.claude/settings.json 의 PreToolUse에 한 번만 등록한다(프로젝트별 등록 불필요).
#     { "matcher": "Bash", "hooks": [
#         { "type": "command", "if": "Bash(git *)", "command": "~/.claude/hooks/fsd-check.sh" } ] }
#   "if"를 `Bash(git commit *)`로 좁히면 `git -C <경로> commit`에서 훅이 아예 돌지 않는다(2026-12-29 실측).
#   그래서 git 명령 전체에서 돌게 하고, 아래에서 git commit인지 다시 확인한다.
#
# 프로젝트별 설정은 필요 없다. 이 스크립트가 스스로 두 가지를 감지한다:
#   (1) FSD 프로젝트인가 — src/ 아래 entities·features·widgets·shared 중 2개 이상 있으면 FSD로 본다.
#       (app·pages는 Next.js 라우팅 규약과 겹쳐 판별에서 제외)
#   (2) eslint-plugin-boundaries가 설정되어 있는가 — 있으면 1단계에서 의존 방향을 자동 검사하고,
#       없으면 그 단계를 건너뛴 뒤 2단계 지시문에 "자동 검사 생략" 안내를 붙인다.
#       (설정 없이 eslint를 돌리면 일반 lint 에러를 의존 방향 위반으로 오판하므로)
# 의존 방향 자동 검사까지 원하는 프로젝트에서만 추가로 설치·설정한다:
#     pnpm add -D eslint-plugin-boundaries
#     eslint 설정에 boundaries/elements(레이어 경로)와 허용 의존 방향을 정의

input=$(cat)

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
  cd "$c_path" 2>/dev/null || exit 0
done

repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$repo_root" || exit 0

# 게이트: 이 프로젝트가 FSD를 쓰는가?
layer_count=0
for layer in entities features widgets shared; do
  if [ -d "src/$layer" ]; then
    layer_count=$((layer_count + 1))
  fi
done
if [ "$layer_count" -lt 2 ]; then
  exit 0
fi

# src의 ts/tsx 파일만 남긴다. core.quotepath=false가 필수다(비ASCII 파일명이 이스케이프되면 필터가 실패).
only_src_ts() { grep -E '^src/.*\.(ts|tsx)$' | sort -u; }

# 이번 커밋에 들어갈 파일(스테이지된 것, 삭제 제외).
# `git add … && git commit`처럼 이어 붙이면 아직 스테이지 전이므로, 그때는 커밋 안 된 변경 전체를 본다.
staged=$(git -c core.quotepath=false diff --cached --name-only --diff-filter=d 2>/dev/null | only_src_ts)
all_changed=$(
  {
    git -c core.quotepath=false diff --name-only --diff-filter=d
    git -c core.quotepath=false diff --cached --name-only --diff-filter=d
    git -c core.quotepath=false ls-files --others --exclude-standard
  } 2>/dev/null | only_src_ts
)
if [ -n "$staged" ]; then
  targets="$staged"
else
  targets="$all_changed"
fi

if [ -z "$targets" ]; then
  exit 0
fi

# "해시<TAB>경로" 목록. 스테이지된 내용이 작업 폴더와 같으면 그 해시, 아니면 작업 폴더의 현재 내용 해시.
blob_list() {
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    h=$(git rev-parse -q --verify ":$f" 2>/dev/null)
    if [ -z "$h" ] || ! git diff --quiet -- "$f" 2>/dev/null; then
      h=$(git hash-object -- "$f" 2>/dev/null)
    fi
    [ -n "$h" ] && printf '%s\t%s\n' "$h" "$f"
  done
}

session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
state_dir="$HOME/.claude/state/fsd-check"
mkdir -p "$state_dir" 2>/dev/null
find "$state_dir" -type f -mtime +7 -delete 2>/dev/null
state_file="$state_dir/${session_id:-unknown}"

# 커밋하려는 파일이 전부 이미 점검한 내용이면 통과한다.
target_blobs=$(printf '%s\n' "$targets" | blob_list)
if [ -f "$state_file" ] && [ -n "$target_blobs" ]; then
  unchecked=$(printf '%s\n' "$target_blobs" | grep -Fxv -f "$state_file")
  if [ -z "$unchecked" ]; then
    exit 0
  fi
fi

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"deny", permissionDecisionReason:$r}}'
  exit 0
}

# 1) 결정적 검사: eslint-plugin-boundaries가 설정되어 있을 때만 수행한다.
#    (위반으로 막힌 경우는 "점검함"으로 기록하지 않는다 — 고칠 때까지 다시 잡아야 하므로)
boundaries_note=""
if grep -lq "boundaries" eslint.config.* .eslintrc.* 2>/dev/null; then
  files=()
  while IFS= read -r f; do
    [ -n "$f" ] && files+=("$f")
  done <<< "$targets"
  if ! eslint_out=$(pnpm -s exec eslint "${files[@]}" 2>&1); then
    deny "$(printf 'FSD 검사기(eslint-plugin-boundaries)가 의존 방향 위반을 발견해 커밋을 멈췄습니다. 아래를 고친 뒤 다시 커밋하세요:\n\n%s' "$eslint_out")"
  fi
else
  boundaries_note=$'\n\n⚠️ 이 프로젝트에는 eslint-plugin-boundaries 설정이 없어 의존 방향 자동 검사를 생략했습니다. 아래 1~4를 직접 확인하고, 자동 검사가 필요하면 사용자에게 플러그인 도입을 제안하세요.'
fi

# 2) 판단형 재검토: 이번 점검을 기록한다(이번 커밋 대상 + 아직 커밋 안 된 다른 src 변경까지).
#    기록을 남기지 못하면 막지 않고 통과한다. Stop 훅과 달리 되돌림 횟수 제한(stop_hook_active)이 없어서,
#    기록 없이 막으면 다시 커밋할 때마다 또 막혀 끝없이 반복되기 때문이다.
{ printf '%s\n%s\n' "$targets" "$all_changed" | sort -u | blob_list > "$state_file"; } 2>/dev/null
if [ ! -f "$state_file" ] || [ ! -s "$state_file" ]; then
  exit 0
fi
list=$(printf '%s\n' "$targets" | sed 's/^/- /')
deny "$(printf '커밋 전 FSD 점검입니다. 아래 파일들이 @rules/fsd-architecture 를 지키는지, 특히 린트가 못 잡는 다음을 확인하세요:\n1) 레이어/슬라이스 배치가 맞는가\n2) 세그먼트(ui/model/api/lib/config) 위치가 맞는가\n3) public API(index.ts)로만 외부에 노출하는가\n4) 도메인 코드(API·훅·쿼리키·도메인 타입)가 entities에 올바로 있는가\n위반이 있으면 고친 뒤, 문제없으면 "FSD 점검 완료"라고만 남기고 같은 커밋 명령을 다시 실행하세요.\n\n커밋할 파일:\n%s%s' "$list" "$boundaries_note")"
