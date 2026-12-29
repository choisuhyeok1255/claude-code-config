# Bash 명령어 사용 규칙

## 핵심 원칙

Bash 도구로 명령을 실행할 때 **파이프, 리다이렉트, 명령 체이닝을 사용하지 않는다**.

이유: Claude Code의 권한 매칭은 명령 전체 문자열 단위로 동작한다.
`Bash(ls *)`, `Bash(grep *)`가 각각 허용되어 있어도 `ls | grep` 은 둘 다 결합된 새 명령으로 인식되어 권한 프롬프트가 매번 뜬다.

## 금지하는 문법

- 파이프: `cmd1 | cmd2`
- 리다이렉트: `>`, `>>`, `<`
- 명령 체이닝: `&&`, `||`, `;`
- 명령 치환에서의 파이프: `$(cmd1 | cmd2)`

예외:
- 사용자가 명시적으로 파이프/체이닝을 요청한 경우
- git 커밋 시 HEREDOC 사용 (`git commit -m "$(cat <<'EOF'...EOF\n)"`) — 시스템 프롬프트에서 요구하는 형식

## 대체 도구

| 원래 쓰던 파이프 | 대체 방법 |
|---|---|
| `ls \| grep pattern` | Glob 툴 또는 `ls *pattern*` 글로브 |
| `cat file \| grep pattern` | Grep 툴 |
| `cat file` | Read 툴 |
| `find . \| xargs cmd` | Glob 툴로 파일 목록 받고 개별 처리 |
| `git log \| grep pattern` | `git log --grep=pattern` (단일 명령) |
| `git log \| head -n` | `git log -n <count>` (단일 명령) |
| `cmd > file` | Write 툴 |
| `cmd >> file` | Read 후 Edit/Write |
| `cmd1 && cmd2` | 두 번의 Bash 호출로 분리 (병렬 가능하면 한 메시지에 함께) |

## 적용 우선순위

1. 전용 도구(Read, Write, Edit, Glob, Grep)로 처리 가능한지 먼저 확인
2. 전용 도구가 없으면 단일 Bash 명령으로 처리 (`--grep`, `-n` 같은 명령 자체 옵션 활용)
3. 그래도 안 되면 Bash를 여러 번 호출로 분리

## 판단 기준

명령에 `|`, `>`, `&&`, `||`, `;` 중 하나라도 들어가면 멈추고 대체 방법을 먼저 고려한다.
