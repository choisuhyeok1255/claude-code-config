"""
Stop 훅: 이번 턴에 Claude가 쓴 답변의 한글 비율을 검사한다.
- 사용자의 마지막 메시지 이후 Claude가 쓴 텍스트(진행 메시지 포함)를 모은다.
- 코드 블록, 인라인 코드, URL은 계산에서 뺀다 (원문 유지가 허용되는 부분).
- 남은 글자 중 한글 비율이 기준보다 낮으면 decision:block으로 한국어 재작성을 요구한다.
- 재작성 중(stop_hook_active)이거나, 글자 수가 적은 짧은 답변은 검사하지 않는다 (무한 반복·오탐 방지).
- 어떤 오류가 나도 조용히 통과시켜 Claude Code 동작을 막지 않는다.
"""
import json
import re
import sys

MIN_LETTERS = 60  # 이보다 글자가 적은 답변은 검사하지 않는다
MIN_HANGUL_RATIO = 0.3  # 한글 / (한글 + 영문) 비율 하한

CODE_BLOCK = re.compile(r"```.*?```", re.S)
INLINE_CODE = re.compile(r"`[^`\n]*`")
URL = re.compile(r"https?://\S+")
HANGUL = re.compile(r"[가-힣ㄱ-ㆎ]")
LATIN = re.compile(r"[A-Za-z]")


def is_real_user_prompt(entry: dict) -> bool:
    """도구 실행 결과가 아닌, 사람이 보낸 메시지(또는 주입된 텍스트)인지 판단한다."""
    if entry.get("type") != "user":
        return False
    content = (entry.get("message") or {}).get("content")
    if isinstance(content, str):
        return True
    if isinstance(content, list):
        return any(block.get("type") == "text" for block in content if isinstance(block, dict))
    return False


def collect_turn_text(transcript_path: str) -> str:
    entries = []
    with open(transcript_path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                entries.append(json.loads(line))
            except json.JSONDecodeError:
                continue

    last_user_index = -1
    for index, entry in enumerate(entries):
        if is_real_user_prompt(entry):
            last_user_index = index

    texts = []
    for entry in entries[last_user_index + 1:]:
        if entry.get("type") != "assistant" or entry.get("isSidechain"):
            continue
        content = (entry.get("message") or {}).get("content")
        if not isinstance(content, list):
            continue
        for block in content:
            if isinstance(block, dict) and block.get("type") == "text":
                texts.append(block.get("text", ""))
    return "\n".join(texts)


def hangul_ratio(text: str) -> tuple[float, int]:
    cleaned = CODE_BLOCK.sub(" ", text)
    cleaned = INLINE_CODE.sub(" ", cleaned)
    cleaned = URL.sub(" ", cleaned)
    hangul = len(HANGUL.findall(cleaned))
    latin = len(LATIN.findall(cleaned))
    total = hangul + latin
    if total == 0:
        return 1.0, 0
    return hangul / total, total


def main() -> None:
    payload = json.load(sys.stdin)
    if payload.get("stop_hook_active"):
        return
    transcript_path = payload.get("transcript_path")
    if not transcript_path:
        return

    text = collect_turn_text(transcript_path)
    ratio, letters = hangul_ratio(text)
    if letters < MIN_LETTERS or ratio >= MIN_HANGUL_RATIO:
        return

    reason = (
        f"[한국어 규칙 위반] 이번 턴 답변의 한글 비율이 {ratio:.0%}로 너무 낮습니다(기준 {MIN_HANGUL_RATIO:.0%}). "
        "사용자는 모든 답변을 한국어로 받기를 원합니다. 방금 영어로 쓴 답변 내용을 빠짐없이 한국어로 다시 작성하세요. "
        "코드·식별자·명령어·URL만 원문을 유지합니다. 사과는 한 줄로 짧게 하고 바로 한국어 답변을 제시하세요."
    )
    print(json.dumps({"decision": "block", "reason": reason}, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
