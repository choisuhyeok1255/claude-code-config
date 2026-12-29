---
paths:
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
---

# 코드 로직 분리 가이드라인

## 핵심 원칙
컴포넌트는 **UI 렌더링만** 담당한다.
비즈니스 로직, 데이터 fetching, 상태 관리는 반드시 분리한다.

---

## 컴포넌트 작성 규칙

### ✅ 컴포넌트가 해야 하는 것
- JSX 렌더링
- Props 받아서 표시
- 이벤트 핸들러를 커스텀 훅 또는 상위에서 받아서 연결

### ❌ 컴포넌트가 하면 안 되는 것
- API 호출 (fetch, axios 등)
- 복잡한 데이터 가공/변환 로직
- 비즈니스 규칙 판단 (예: 권한 체크, 가격 계산 등)
- 30줄 이상의 커스텀 훅 없는 useState 나열

### 판단 기준
컴포넌트 파일에서 JSX를 제외한 로직이 30줄을 넘으면 분리를 검토한다.

---

## 레이어 분리 구조

폴더를 **어떤 구조로 나눌지**(아키텍처)는 [[fsd-architecture]]를 따른다.
이 문서는 코드를 **무엇으로 분리할지**(컴포넌트 / 훅 / 서비스 / 유틸)만 규정하며,
그 분리된 코드가 놓이는 위치(FSD 세그먼트 `ui/model/api/lib/config`)는 [[fsd-architecture]]에 정의되어 있다.

---

## 커스텀 훅 분리 규칙

아래 경우엔 반드시 커스텀 훅으로 분리한다:

- `useState` + `useEffect` 조합이 같이 쓰일 때
- 같은 상태 로직이 2개 이상 컴포넌트에서 반복될 때
- 폼 입력/검증 로직
- API 호출과 로딩/에러 상태 관리

```ts
// ❌ 컴포넌트 안에 전부 때려넣기
function UserProfile() {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => {
    setLoading(true);
    fetch('/api/user')
      .then(res => res.json())
      .then(data => setUser(data))
      .catch(err => setError(err))
      .finally(() => setLoading(false));
  }, []);

  // ... JSX
}

// ✅ 훅으로 분리
// hooks/useUser.ts
function useUser() {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => { ... }, []);

  return { user, loading, error };
}

// components/UserProfile.tsx
function UserProfile() {
  const { user, loading, error } = useUser();
  // JSX만
}
```

---

## API 호출 분리 규칙

API 호출은 반드시 `services/` 또는 `api/` 폴더에 분리한다.
훅 안에서도 직접 fetch/axios를 쓰지 않는다.

```ts
// ❌ 훅 안에서 직접 호출
function useUser() {
  useEffect(() => {
    axios.get('/api/user/123').then(...);
  }, []);
}

// ✅ service로 분리
// services/userService.ts
export const userService = {
  getUser: (id: string) => axios.get(`/api/user/${id}`),
  updateUser: (id: string, data: UserUpdateDto) => axios.put(`/api/user/${id}`, data),
};

// hooks/useUser.ts
function useUser(id: string) {
  useEffect(() => {
    userService.getUser(id).then(...);
  }, [id]);
}
```

---

## 유틸 함수 분리 규칙

아래 경우엔 `utils/`로 분리한다:

- 데이터 포맷 (날짜, 금액, 전화번호 등)
- 배열/객체 변환
- 조건 판단 순수 함수

```ts
// ❌ 컴포넌트 안에 인라인
function PriceTag({ price }: { price: number }) {
  const formatted = price.toLocaleString('ko-KR') + '원';
  return <span>{formatted}</span>;
}

// ✅ utils로 분리
// utils/format.ts
export const formatPrice = (price: number) =>
  price.toLocaleString('ko-KR') + '원';

// components/PriceTag.tsx
function PriceTag({ price }: { price: number }) {
  return <span>{formatPrice(price)}</span>;
}
```

---

## 타입 정의 규칙

- Props 타입은 컴포넌트 파일 상단에 정의 (단순한 경우)
- 여러 곳에서 쓰이는 타입은 `types/` 폴더로 분리
- API 응답 타입은 반드시 `types/` 또는 `services/`에 정의

```ts
// types/user.ts
export type User = {
  id: string;
  name: string;
  email: string;
};

export type UserUpdateDto = Pick<User, 'name' | 'email'>;
```

---

## 컴포넌트 크기 기준

| 기준 | 권장 |
|------|------|
| 컴포넌트 파일 전체 | 150줄 이하 |
| JSX 반환부 | 50줄 이하 |
| 커스텀 훅 | 80줄 이하 |
| 유틸 함수 하나 | 20줄 이하 |

위 기준을 초과하면 분리를 제안한다.

---

## 코드 리뷰 체크리스트

새 컴포넌트/훅 작성 시 아래를 확인한다:

- [ ] 컴포넌트에 API 호출이 직접 있지 않은가
- [ ] 반복되는 상태 로직을 훅으로 분리했는가
- [ ] 데이터 포맷 함수를 utils로 분리했는가
- [ ] 타입이 명시적으로 선언되어 있는가
- [ ] 컴포넌트가 150줄을 넘지 않는가
