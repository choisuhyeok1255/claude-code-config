@rules/work-confirmation.md
@rules/verification.md
@rules/recommendation.md
@rules/code-cleanup.md
@rules/bash-commands.md
@rules/rule-conflict-check.md
@rules/explanation-level.md
@rules/risk-anticipation.md
@rules/claude-worktree.md
@rules/adr-convention.md
@rules/second-brain.md
@rules/research-thoroughness.md
@rules/tdd.md
@rules/question-quote.md
@rules/feature-doc.md
@rules/step-split.md

<!--
코드 작성 규칙 10개는 위 목록에 넣지 않는다. 각 파일 맨 위의 `paths:` 덕분에
ts·tsx·js·jsx 파일을 읽거나 고칠 때만 자동으로 읽힌다 (~/.claude/rules/ 폴더 규칙의 기본 동작).
여기에 `@rules/…`로 적으면 `paths:`와 상관없이 항상 읽히므로 적지 않는다.
- logic-separation, fsd-architecture, code-style, react-query, useeffect-convention,
  props-handler-convention, modal-state, file-description, number-format, toast-convention
-->

## TodoWrite 언어

TodoWrite로 작성하는 모든 항목은 반드시 한국어로 작성한다.

## 응답 언어

최종 답변뿐 아니라 도구 실행 사이의 짧은 진행 메시지("~를 확인할게요", "~ 완료" 등)와 훅 피드백에 대한 한 줄 응답까지 **모든 메시지를 한국어로** 쓴다. 코드·식별자·명령어만 원문을 유지한다.
