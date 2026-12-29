---
paths:
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
---

# 코드 흐름 보고 규칙

[[work-confirmation]] 5단계(작업 완료 보고)의 "작업한 내용"을 **사용자 동작별 코드 흐름**으로 쓰는 형식이다.
코드 파일을 읽거나 고칠 때만 펼쳐지도록 [[work-confirmation]]에서 떼어 냈다 (항상 읽히는 규칙의 양을 줄이기 위함).

- 근거: 바뀐 조각만 보면 서로 어떻게 이어지는지, 왜 그렇게 했는지 알 수 없다. 나중에 이슈가 생겨도 처음 보는 코드가 되지 않게 하기 위함

## 흐름 형식

1. 제목: `### 흐름 N. <사용자 동작과 그 결과>` — 사용자 동작마다 흐름 하나
2. 한 줄 지도: 동작에서 결과까지 거치는 칸을 순서대로 적고, 바뀐 칸에 번호(①②…)와 마커(🟢 새 파일·추가 / 🟡 변경)를 붙인다. 바뀌지 않은 칸은 `변경 없음`으로 지도에만 적는다
3. 바뀐 칸마다 아래 네 가지를 쓴다
   - **무엇을**: 이 칸이 이제 하는 일
   - **왜**: 고친 이유 / 새로 만든 이유 (그 전에는 무엇이 안 됐는지)
   - **왜 이 방법**: 다른 방법이 실제로 있었으면 고른 이유와 감수한 단점, 규칙을 따랐으면 규칙 이름(도메인 문서 규칙·[[logic-separation]] 등). 지어낸 대안으로 칸을 채우지 않는다
   - **코드**: 고친 곳은 Before/After, 새로 만든 곳은 After만 ([[work-confirmation]] 5단계 "코드 표시 규칙"을 그대로 따른다)
4. 흐름 끝에 `### 그 밖의 변경 (흐름에 끼지 않는 것)` — 타입·상수 추가, 함수 모양이 바뀌어 함께 고친 다른 사용처(영향받은 곳) 등. [[work-confirmation]] 5단계 "변경 단위 형식"으로 쓴다

- "왜"와 "왜 이 방법"에는 대화·도메인 문서에서 확정된 이유와 실제로 따른 규칙만 쓴다. 추측하지 않는다
- 한 파일이 여러 흐름에 걸치면 처음 나온 흐름에서 설명하고, 뒤 흐름의 지도에는 `흐름 1 ②와 같음`으로 적는다
- 칸별 "왜"는 커밋 메시지 본문에도 한 줄씩 남는다 (`commit-plan.md` "커밋 메시지 규칙") — 대화가 끝나도 `git blame` → 커밋으로 다시 찾을 수 있게

## 예시

````
### 흐름 1. 쿠폰 코드를 입력하고 적용을 누르면 할인이 적용된다

[쿠폰 코드 입력 → 적용 클릭]
 → ① CouponForm.tsx handleSubmit 🟡 → ② useApplyCoupon.ts 🟢 새 파일 → ③ cartApi.applyCoupon 🟢
 → (성공) 장바구니 다시 불러오기 useCart 변경 없음 → ④ calcTotal.ts 🟡 → ⑤ CartSummary.tsx 🟡

① `features/apply-coupon/ui/CouponForm.tsx` handleSubmit — 🟡 변경
- 무엇을: 입력한 코드의 앞뒤 공백을 지우고 쿠폰 적용 요청을 보낸다. 요청 중에는 버튼을 막는다
- 왜: 지금까지는 제출해도 아무 일도 하지 않았다
- 왜 이 방법: 요청은 ② 훅에 맡겼다(`logic-separation` — 컴포넌트에 API 호출 금지). 공백 제거는 docs/cart.md 규칙, 버튼 막기는 두 번 눌러 요청이 두 번 가는 것 방지
- Before:
  ```tsx
  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
  };
  ```
- After:
  ```tsx
  const { mutate: applyCoupon, isPending } = useApplyCoupon();  // 🟢 추가
  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
    const trimmed = code.trim();  // 🟢 추가
    if (!trimmed) return;         // 🟢 추가
    applyCoupon(trimmed);         // 🟢 추가
  };
  ```

② `features/apply-coupon/api/useApplyCoupon.ts` — 🟢 새로 만듦
- 무엇을: 쿠폰 코드를 서버에 보내고, 성공하면 장바구니를 다시 불러오게 한다
- 왜 새로: 쿠폰 적용을 맡는 훅이 없었다
- 왜 이 방법: useCart에 넣지 않고 features 슬라이스로 뺐다(FSD — 사용자 동작 하나 = feature 하나). 응답을 화면 상태에 직접 넣지 않고 다시 불러온다 — 서버 값이 기준이어야 화면과 어긋나지 않음, 대신 요청이 한 번 더 간다
- After:
  ```ts
  export const useApplyCoupon = () => {
    const queryClient = useQueryClient();

    return useMutation({
      mutationFn: (code: string) => cartApi.applyCoupon(code),
      onSuccess: () => {
        queryClient.invalidateQueries({ queryKey: cartKeys.detail() });
      },
    });
  };
  ```

③ ~ ⑤ …

### 그 밖의 변경 (흐름에 끼지 않는 것)
- `pages/checkout/ui/CheckoutPage.tsx` — calcTotal이 객체를 돌려주게 바뀐 데 맞춤 (영향받은 곳)
  - 변경 이유: 결제 페이지도 같은 함수를 쓴다. 고치지 않으면 "[object Object]"가 보인다
````
