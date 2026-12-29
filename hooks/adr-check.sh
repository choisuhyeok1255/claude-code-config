#!/usr/bin/env bash
#
# ADR(결정 기록) 커밋 직전 점검 (PreToolUse hook — Bash의 git commit)
# - Claude가 git commit을 실행하기 직전에, 이번에 커밋할 변경에 ADR로 남길 결정이 있었는지
#   재검토하도록 커밋을 한 번 막는다(deny). 점검이 끝나면 Claude가 같은 커밋을 다시 실행한다.
# - ADR 대상 여부는 "판단"이 필요해 셸로 결정할 수 없으므로, 훅은 막기만 하고 판단은 Claude에게 맡긴다.
# - 예전에는 Stop 훅(답변을 마칠 때마다)이었다. 커밋하지 않은 변경이 남아 있는 동안 답변마다 끼어들어
#   사용자 질문을 덮는 문제가 있어, 2026-12-29에 커밋 직전으로 옮겼다. ADR은 커밋되는 결정만 의미가 있으므로
#   커밋 직전에 한 번 보면 놓치지 않는다.
# - docs/adr/ 가 없으면 통과한다 = ADR을 도입하지 않은 프로젝트에서는 아무 일도 하지 않는다.
# - docs/ 아래 파일만 커밋하면 통과한다(도메인 문서·ADR 자체의 커밋에서 또 묻지 않게). 테스트·코드 커밋은 점검한다.
# - 이미 점검한 내용이면 통과한다. 점검할 때 "파일 경로 + 내용 지문(blob 해시)"을 그 저장소의
#   .git/claude-adr-check-last 에 적어 두고, 커밋하려는 파일이 전부 거기 있으면 다시 묻지 않는다.
#   그래서 한 번의 마감에서 커밋을 여러 개 나눠 해도 첫 커밋에서 한 번만 묻는다.
#   (첫 점검 때 스테이지된 파일뿐 아니라 커밋 안 된 변경 전체를 함께 기록하기 때문)
# - 프로젝트별 제외 폴더: 그 프로젝트의 .claude/adr-check-ignore 에 한 줄에 하나씩 경로 앞부분을 적으면
#   (예: materials/) 그 경로의 파일은 점검하지 않는다. # 으로 시작하는 줄과 빈 줄은 무시한다.
# - 점검 메시지는 짧게 보낸다(2026-11-21 운영자 요청: 메시지가 답보다 길어 스크롤해야 했음).
#
# 등록: ~/.claude/settings.json 의 PreToolUse에 한 번만 등록한다(프로젝트별 등록 불필요).
#     { "matcher": "Bash", "hooks": [
#         { "type": "command", "if": "Bash(git *)", "command": "~/.claude/hooks/adr-check.sh" } ] }
#   "if"를 `Bash(git commit *)`로 좁히면 `git -C <경로> commit`에서 훅이 아예 돌지 않는다(2026-12-29 실측).
#   그래서 git 명령 전체에서 돌게 하고, 아래에서 git commit인지 다시 확인한다.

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

# ADR을 도입하지 않은 프로젝트면 아무 일도 하지 않는다.
if [ ! -d "docs/adr" ]; then
  exit 0
fi

# 점검 대상에서 뺄 파일: docs/ 하위 + 프로젝트별 제외 폴더.
# core.quotepath=false가 필수다. 기본값이면 한글 등 비ASCII 파일명이 따옴표+이스케이프로 나와 필터가 실패한다.
ignore_file=".claude/adr-check-ignore"
filter_paths() {
  grep -v '^docs/' | awk -v list="$ignore_file" '
    BEGIN {
      while ((getline line < list) > 0) {
        sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
        if (line != "" && substr(line, 1, 1) != "#") prefixes[++n] = line
      }
    }
    {
      for (i = 1; i <= n; i++) if (index($0, prefixes[i]) == 1) next
      print
    }' | sort -u
}

# 이번 커밋에 들어갈 파일(스테이지된 것, 삭제 제외).
# `git add … && git commit`처럼 한 명령에 이어 붙이면 아직 스테이지 전이므로, 그때는 커밋 안 된 변경 전체를 본다.
staged=$(git -c core.quotepath=false diff --cached --name-only --diff-filter=d 2>/dev/null | filter_paths)
all_changed=$(
  {
    git -c core.quotepath=false diff --name-only --diff-filter=d
    git -c core.quotepath=false diff --cached --name-only --diff-filter=d
    git -c core.quotepath=false ls-files --others --exclude-standard
  } 2>/dev/null | filter_paths
)
if [ -n "$staged" ]; then
  targets="$staged"
else
  targets="$all_changed"
fi

if [ -z "$targets" ]; then
  exit 0
fi

# "해시<TAB>경로" 목록. 스테이지된 파일은 스테이지된 내용, 나머지는 작업 폴더의 현재 내용 기준.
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

git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null)
state_file=""
[ -n "$git_dir" ] && state_file="$git_dir/claude-adr-check-last"

# 커밋하려는 파일이 전부 이미 점검한 내용이면 통과한다.
target_blobs=$(printf '%s\n' "$targets" | blob_list)
if [ -n "$state_file" ] && [ -f "$state_file" ] && [ -n "$target_blobs" ]; then
  unchecked=$(printf '%s\n' "$target_blobs" | grep -Fxv -f "$state_file")
  if [ -z "$unchecked" ]; then
    exit 0
  fi
fi

# 이번 점검을 기록한다: 이번 커밋 대상 + 아직 커밋 안 된 다른 변경까지(다음 커밋들에서 다시 묻지 않게).
# 기록을 남기지 못하면 막지 않고 통과한다. Stop 훅과 달리 되돌림 횟수 제한(stop_hook_active)이 없어서,
# 기록 없이 막으면 다시 커밋할 때마다 또 막혀 끝없이 반복되기 때문이다.
if [ -z "$state_file" ]; then
  exit 0
fi
{ printf '%s\n%s\n' "$targets" "$all_changed" | sort -u | blob_list > "$state_file"; } 2>/dev/null
if [ ! -f "$state_file" ] || [ ! -s "$state_file" ]; then
  exit 0
fi

total=$(printf '%s\n' "$targets" | wc -l | tr -d ' ')
shown=$(printf '%s\n' "$targets" | head -n 3 | paste -sd ',' - | sed 's/,/, /g')
if [ "$total" -gt 3 ]; then
  shown="$shown 외 $((total - 3))개"
fi

reason=$(printf 'ADR 점검 — 커밋할 파일 %s개 (%s)\n이번 작업에 대안 중 선택·되돌리기 비쌈·구조/의존성 변경·기존 ADR 뒤집기에 해당하는 결정이 있으면 사용자에게 "ADR로 남길까요?"라고 묻고 답을 받은 뒤 커밋하세요. 없으면 "ADR 대상 없음"만 한 줄로 남기고 같은 커밋 명령을 다시 실행하세요. 기존 ADR은 docs/adr/를 보세요.' "$total" "$shown")

jq -n --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"deny", permissionDecisionReason:$r}}'
exit 0
