---
paths:
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
---

# React Query 사용 규칙

## 핵심 원칙

`@tanstack/react-query`로 서버 상태를 다룰 때 아래 컨벤션을 따른다.
**쿼리키는 한 곳에서 관리하고, 무효화는 그 키를 재사용한다.**

이 문서는 React Query 고유 규칙만 다룬다. 아래는 다른 rule을 그대로 따른다.

- **코드 위치** — 순수 호출 함수는 `api` 세그먼트, `useQuery`/`useMutation` 훅은 `model` 세그먼트. ([[logic-separation]], [[fsd-architecture]])
- **구조분해 네이밍** — `data`/`mutate`/`isPending` 등의 rename. ([[code-style]]의 "React Query 구조분해 네이밍")

---

## 쿼리키 팩토리

`queryKey`를 `useQuery`/`useMutation`에 **인라인 배열로 직접 적지 않는다.**
도메인별 **쿼리키 팩토리 객체**를 `model` 세그먼트에 정의하고 그것으로 키를 만든다.

```ts
// model/contentKeys.ts
export const contentKeys = {
  all: ['contents'] as const,
  lists: () => [...contentKeys.all, 'list'] as const,
  list: (params: ContentListParams) => [...contentKeys.lists(), params] as const,
  detail: (id: number) => [...contentKeys.all, 'detail', id] as const,
};
```

```ts
// ❌ 인라인 키
useQuery({ queryKey: ['contents', filters, page], ... });

// ✅ 팩토리 키
useQuery({ queryKey: contentKeys.list({ filters, page, length }), ... });
```

- 계층 구조(`all` → `lists()`/`detail()` → `list(params)`)로 만들어 상위 키로 하위를 한 번에 무효화할 수 있게 한다.
- **이유**: `useQuery`와 `invalidateQueries`가 같은 키를 공유해 키 불일치·오타를 막는다. 인라인으로 흩어지면 한쪽만 바뀌어 캐시가 어긋난다.

### 처음부터 팩토리로 고정

- **쿼리가 1개뿐이어도, 무효화하는 곳이 아직 없어도 처음부터 팩토리로 정의한다.** "쿼리가 적으니 인라인으로 시작했다가 나중에 전환"하지 않는다.
- **이유**: 인라인으로 시작하면 나중에 `useMutation`/무효화가 붙을 때 전환 비용과 누락 위험이 생긴다. 처음부터 팩토리로 고정하면 도입 시점을 고민할 필요가 없고 모든 쿼리가 동일한 형태를 유지한다.
- 쿼리 하나짜리 작은 화면이라도 도메인 `xxxKeys.ts`를 만든다(보일러플레이트가 조금 늘더라도 일관성을 우선한다).

---

## 무효화 (invalidation)

`useMutation`의 `onSuccess` 등에서 관련 쿼리를 무효화할 때 **팩토리 키를 재사용**한다.

```ts
const queryClient = useQueryClient();
const { mutate: addContent, isPending: isAdding } = useMutation({
  mutationFn: addContent,
  onSuccess: () => {
    queryClient.invalidateQueries({ queryKey: contentKeys.all }); // 팩토리 키 재사용
  },
});
```

- 인라인 키로 무효화하지 않는다.
- 무효화 범위는 팩토리 계층으로 조절한다(전체는 `all`, 목록만은 `lists()`).

---

## 페이지네이션 / 연속 조회

`page`가 바뀌며 연속 조회하는 경우(서버 페이징 등) `placeholderData: keepPreviousData`로 이전 데이터를 유지해 깜빡임을 줄인다.

```ts
useQuery({
  queryKey: contentKeys.list(params),
  queryFn: ...,
  placeholderData: keepPreviousData,
});
```

---

## 에러 처리

- 서버 에러의 **공통 처리(토스트·정규화)는 axios 인스턴스의 인터셉터 등 공통 레이어에 맡긴다.** 훅/컴포넌트에서 같은 에러를 중복으로 토스트하지 않는다.
- 특정 화면에서 **개별 에러 UI**(빈 화면 메시지 등)가 필요한 경우에만 훅의 `isError`/`error`로 처리한다.
- 성공/에러 토스트를 언제 자동으로 붙이는지(성공 mutation, 인터셉터가 못 잡는 클라 검증 실패 등)는 [[toast-convention]]을 따른다.

---

## 판단 기준

새 쿼리/뮤테이션을 추가할 때 점검한다.

- [ ] 호출 함수는 `api`, 훅은 `model`에 있는가 ([[logic-separation]])
- [ ] `queryKey`를 팩토리로 만들었는가 (인라인 배열 금지)
- [ ] 무효화에 팩토리 키를 재사용했는가
- [ ] 구조분해 결과를 rename했는가 ([[code-style]])
