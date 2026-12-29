#!/bin/bash
# UserPromptSubmit 훅: 사용자가 메시지를 보낼 때마다 "한국어로 답변" 지시를 모델 컨텍스트에 덧붙인다.
# 긴 대화·영어 자료가 많을 때 응답이 영어로 새는 것을 줄이기 위한 상기용 알림이다.
cat <<'EOF'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"[언어 규칙] 이번 턴의 모든 출력(도구 사이 진행 메시지, 표·목록 설명, 최종 답변)은 반드시 한국어로 쓴다. 코드·식별자·명령어·URL만 원문을 유지한다. 영어 자료·도구 결과·서브에이전트 보고를 정리할 때도 한국어로 옮겨 쓴다."}}
EOF
