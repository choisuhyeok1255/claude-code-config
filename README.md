# claude-code-config

Claude Code 개인 설정(`~/.claude`)이다. 이 폴더 자체가 git 저장소이고, `.gitignore`가 허용 목록 방식이다 — 전부 막은 뒤 `!`로 적은 설정만 올린다.

## 폴더 구성

| 경로 | 역할 |
|---|---|
| `CLAUDE.md` | 모든 프로젝트에서 세션 시작 때 읽는 전역 지시. 항상 적용할 규칙만 불러온다 |
| `rules/` | 작업 규칙. `paths:`가 있는 규칙(코드 작성 규칙, 코드 흐름 보고 규칙)은 해당 파일을 읽거나 고칠 때만 적용된다 |
| `commands/` | 슬래시 커맨드 (`/commit`, `/finish-task`, `/finalize`, `/codereview`, `/test-review`, `/adr` 등) |
| `hooks/` | 자동 점검 스크립트 (커밋 직전 ADR·FSD·비밀값·console.log 점검, 한국어 응답 점검) |
| `skills/feature-planner/` | 큰 기능을 인터뷰로 기획해 도메인 문서에 쓰는 스킬 |
| `settings.json` | 권한·훅 등록 등 Claude Code 설정 |
| `.mcp.json` | MCP 서버 설정 |

## 작업 흐름 요약

작업 파악 → (단계 나누기) → 도메인 문서 `docs:` 커밋 → (TDD면) 테스트 승인 후 `test:` 커밋 → 구현 → 검증 → 완료 보고 → 커밋 계획을 한 번 확인받고 리뷰·커밋·push

- **도메인 문서**: 각 프로젝트의 `docs/<도메인>.md`. 장바구니·주문처럼 큰 주제마다 하나씩 두고, "이 기능은 이렇게 동작해야 한다"는 규칙을 코드보다 먼저 적는다 (`rules/feature-doc.md`)

## 주의

- 공개 저장소다. `settings.json` 등에 토큰·비밀번호를 직접 쓰지 않는다. Claude가 커밋할 때는 `hooks/secret-check.sh`가 gitleaks로 한 번 더 검사한다 (터미널에서 직접 하는 커밋은 검사하지 않는다).
- 대화 기록·메모리(`projects/`), 백업(`backups/`), 캐시 등은 올리지 않는다.
