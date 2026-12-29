#!/usr/bin/env bash
#
# console.log 커밋 직전 점검 (PreToolUse hook — Bash의 git 명령 중 git commit)
# - Claude가 git commit을 실행하기 직전에, 아직 커밋하지 않은 코드 변경 전체에서 "새로 추가된 줄" 중
#   console.log가 든 줄을 센다. 있으면 커밋을 한 번 막고(deny), @rules/code-cleanup 대로 사용자에게 제거 여부를 묻게 한다.
#   사용자가 유지하기로 하면 Claude가 같은 커밋을 다시 실행하고, 이때는 통과한다.
# - 규칙 문장만으로는 Claude가 잊으면 그냥 커밋되므로, 묻는 시점을 훅으로 고정했다(2026-12-29).
# - 세는 범위: 이번 커밋에 들어갈 것만이 아니라 "스테이지된 것 + 커밋 안 된 변경 전체(새 파일 포함)"다.
#   알린 범위와 "이미 물어봄"으로 기록하는 범위를 같게 해서, 커밋을 여러 개로 나눠도 빠지는 것 없이 한 번만 묻기 위함이다
#   (2026-12-29 사용자 결정). 방법은 secret-check.sh와 같다 — 실제 스테이지를 임시 파일로 복사해 `git add -A`.
#   그래서 커밋마다 작업 폴더를 secret-check.sh와 한 번씩, 두 번 훑고, 새 파일 내용이 .git/objects에 남는다(gc 때 정리).
# - 새로 추가된 줄만 센다. 원래 있던 console.log까지 세면 커밋할 때마다 같은 질문이 반복되기 때문이다.
#   이름만 바뀐 파일(git mv)은 이름 변경으로 알아봐서(-M) 원래 있던 줄을 새 줄로 세지 않는다.
# - 코드 파일(js·jsx·ts·tsx·mjs·cjs·vue·svelte)만 본다. 규칙 문서(.md)처럼 "console.log"라는 글자를
#   설명으로 담은 파일을 고칠 때 막히지 않게 하기 위함이다.
# - 한 줄에 console.log가 둘이어도 1줄로 센다. 그래서 메시지는 "console.log가 든 줄 N개"라고 쓴다.
# - diff는 사용자 git 설정(외부 diff 도구, textconv, 접두어 설정)과 상관없이 git 기본 형식으로 뽑는다(출력을 읽어야 하므로).
# - 이미 물어본 줄이면 통과한다. 센 줄 전부를 "파일 경로 + console.log 줄 내용(앞뒤 공백 제거)"으로 그 저장소의
#   .git/claude-console-log-check-last 에 적어 두고, 지금 줄이 전부 거기 있으면 다시 묻지 않는다.
#   console.log가 없는 다른 파일만 고치거나, 일부만 지우고 나머지를 남기거나, 들여쓰기만 바꾸면 다시 묻지 않는다.
#   새 console.log 줄이 생기거나(같은 내용의 줄이 하나 더 생기는 것 포함) 기존 줄 내용이 바뀌면 다시 묻는다(2026-12-29 사용자 결정).
#   기록은 실행할 때마다 지금 상태로 바뀐다 — 지웠거나 커밋한 줄은 빠지므로, 나중에 같은 줄을 다시 넣으면 다시 묻는다.
#
# 등록: ~/.claude/settings.json 의 PreToolUse에 한 번만 등록한다(프로젝트별 등록 불필요).
#     { "matcher": "Bash", "hooks": [
#         { "type": "command", "if": "Bash(git *)", "command": "~/.claude/hooks/console-log-check.sh" } ] }
#   "if"를 `Bash(git commit *)`로 좁히면 `git -C <경로> commit`에서 훅이 아예 돌지 않는다(2026-12-29 실측).
#   그래서 git 명령 전체에서 돌게 하고, 아래에서 git commit인지 다시 확인한다.
# 한계: `cd <경로> && git commit`처럼 다른 폴더로 옮겨 가서 하는 커밋, `--git-dir=`로 저장소를 바꾸는 커밋은 cwd 기준으로 센다.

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

# 임시 스테이지에 커밋 안 된 변경 전체를 담는다. 실패하면 막지 않고 통과한다(점검을 못 했을 뿐 커밋을 막을 이유는 없음).
tmp_dir=$(mktemp -d 2>/dev/null) || exit 0
trap 'rm -rf "$tmp_dir"' EXIT
tmp_index="$tmp_dir/index"
real_index=$(git rev-parse --git-path index 2>/dev/null)
[ -f "$real_index" ] && cp "$real_index" "$tmp_index"
GIT_INDEX_FILE="$tmp_index" git add -A 2>/dev/null || exit 0

# 비교 기준: 마지막 커밋. 첫 커밋 전 저장소면 빈 트리(git의 고정 해시)와 비교한다.
base=$(git rev-parse -q --verify HEAD 2>/dev/null) || base=4b825dc642cb6eb9a060e54bf8d69288fbee4904

code_re='\.(js|jsx|ts|tsx|mjs|cjs|vue|svelte)$'

# 사용자 설정과 상관없이 기본 형식의 diff를 뽑는다.
# --no-ext-diff·--no-textconv: 외부 diff 도구·변환 드라이버가 출력을 바꾸거나 비우지 않게.
# --src-prefix·--dst-prefix: diff.mnemonicPrefix·diff.noprefix 설정과 상관없이 머리줄을 a/·b/로.
plain_diff() {
  GIT_INDEX_FILE="$tmp_index" git -c core.quotepath=false diff --cached -M --no-color \
    --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ "$@" "$base" 2>/dev/null
}

# diff에서 새로 추가된 줄 중 console.log가 든 줄을 하나씩 뽑는다(표준 입력으로 diff를 받음).
# 출력: "경로<TAB>줄 내용"(앞뒤 공백·줄 끝 \r을 뗀 것), 정렬해 둔다.
# 앞뒤 공백·\r을 떼는 건 들여쓰기나 줄바꿈 방식(LF·CRLF)만 바뀐 줄을 같은 줄로 보기 위함이다.
# 머리줄 "+++ b/<경로>"는 "diff --git" 줄 뒤, 첫 "@@" 전에만 나온다. 그 밖의 "+++ …"는 내용이 "++ "로 시작하는 추가된 줄이다.
# "+++ /dev/null"은 삭제라 건너뛴다. 파일 이름에 공백이 있으면 git이 머리줄 끝에 탭을 붙이고,
# 탭·따옴표·역슬래시가 있으면 "b/…"처럼 따옴표로 감싸므로 둘 다 떼어 낸다(감싼 경로 속 \t 같은 표기는 그대로 둔다).
# awk·sort를 LC_ALL=C로 돌리는 건 UTF-8이 아닌 바이트가 있어도 macOS awk가 멈추지 않고, 정렬 기준이 comm과 같게 하기 위함이다.
console_lines() {
  LC_ALL=C awk -v code_re="$code_re" '
      /^diff --git / { in_header = 1; file = ""; next }
      in_header && /^@@/ { in_header = 0 }
      in_header && /^\+\+\+ / {
        file = ""
        if ($0 != "+++ /dev/null") {
          h = substr($0, 5); sub(/\t$/, "", h)
          if (h ~ /^"/) { h = substr(h, 2); sub(/"$/, "", h) }
          file = substr(h, 3)
          if (file !~ code_re) file = ""
        }
        next
      }
      in_header { next }
      file != "" && /^\+/ && /console\.log/ {
        line = substr($0, 2); gsub(/^[ \t\r]+|[ \t\r]+$/, "", line)
        printf "%s\t%s\n", file, line
      }' \
  | LC_ALL=C sort
}

lines=$(plain_diff -U0 | console_lines)

git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null)
[ -z "$git_dir" ] && exit 0
state_file="$git_dir/claude-console-log-check-last"

# 새로 추가된 console.log가 없으면 기록도 비운다(지운 줄을 나중에 다시 넣으면 다시 묻게).
if [ -z "$lines" ]; then
  rm -f "$state_file"
  exit 0
fi

# 이미 물어본 줄을 읽는다. 기록 첫 줄은 "head <기록할 때의 비교 기준 커밋>", 나머지는 "경로<TAB>줄 내용"이다.
# 그 사이에 커밋이 생겼으면, 그 커밋들로 들어간 console.log 줄만큼 기록에서 뺀다.
# 커밋된 줄은 이제 "새로 추가된 줄"이 아니므로, 나중에 같은 내용의 줄을 또 넣으면 다시 묻기 위함이다.
# 커밋을 나눠서 하면 아직 커밋 안 한 줄은 기록에 남아 다시 묻지 않는다.
# 기준 커밋을 찾을 수 없거나(리베이스 등) 예전 형식의 기록이면 기록을 버린다 — 한 번 더 물을 뿐 빠뜨리지는 않는다.
asked=""
if [ -f "$state_file" ]; then
  old_head=$(sed -n '1s/^head //p' "$state_file")
  if [ -n "$old_head" ] && [ "$old_head" = "$base" ]; then
    asked=$(sed '1d' "$state_file" | LC_ALL=C sort)
  elif [ -n "$old_head" ] && git cat-file -e "$old_head" 2>/dev/null; then
    committed=$(git -c core.quotepath=false diff -M -U0 --no-color --no-ext-diff --no-textconv \
      --src-prefix=a/ --dst-prefix=b/ "$old_head" "$base" 2>/dev/null | console_lines)
    asked=$(LC_ALL=C comm -23 <(sed '1d' "$state_file" | LC_ALL=C sort) <(printf '%s\n' "$committed"))
  fi
fi

# 지금 줄 중 아직 물어보지 않은 줄. 같은 줄이 여러 개면 그 개수까지 비교한다(comm은 반복된 줄을 하나씩 짝지음).
# 그래서 다른 파일만 고치거나 console.log 일부만 지우면 다시 묻지 않고, 새 console.log 줄이 생기면 다시 묻는다.
unchecked=$(LC_ALL=C comm -23 <(printf '%s\n' "$lines") <(printf '%s\n' "$asked"))

# 기록을 지금 상태로 바꾼다(지운 줄은 빠진다). 통과할 때도 바꿔야 기록이 쌓이지 않는다.
# 기록을 남기지 못하면 막지 않고 통과한다(기록 없이 막으면 다시 커밋할 때마다 또 막혀 끝없이 반복됨).
if ! { printf 'head %s\n%s\n' "$base" "$lines" > "$state_file"; } 2>/dev/null; then
  exit 0
fi
if [ -z "$unchecked" ]; then
  exit 0
fi

# 파일별 줄 수. 출력: "개수<TAB>경로", 경로 순.
counts=$(printf '%s\n' "$lines" | LC_ALL=C awk -F '\t' '{ n[$1]++ } END { for (f in n) printf "%d\t%s\n", n[f], f }' \
  | LC_ALL=C sort -t "$(printf '\t')" -k2)

total=$(printf '%s\n' "$counts" | LC_ALL=C awk -F '\t' '{ s += $1 } END { print s }')
file_count=$(printf '%s\n' "$counts" | wc -l | tr -d ' ')
details=$(printf '%s\n' "$counts" | head -n 5 | LC_ALL=C awk -F '\t' '{ printf "- %s: %d줄\n", $2, $1 }')
if [ "$file_count" -gt 5 ]; then
  details="$details"$'\n'"- 외 파일 $((file_count - 5))개"
fi

reason=$(printf 'console.log 점검 — 아직 커밋하지 않은 코드에 새로 추가된 console.log가 든 줄이 %s개 있습니다 (이번 커밋에 안 넣는 파일 포함).\n%s\n\n사용자에게 "커밋 전 console.log가 든 줄이 %s개 있습니다. 제거할까요?"라고 묻고 답을 받으세요(@rules/code-cleanup). 유지하기로 하면 같은 커밋 명령을 다시 실행하고, 제거하기로 하면 지운 뒤 다시 커밋하세요.' "$total" "$details" "$total")

jq -n --arg r "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"deny", permissionDecisionReason:$r}}'
exit 0
