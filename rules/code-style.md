---
paths:
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
---

# 코드 스타일 가이드라인

## 얼리 리턴 (Early Return)

조건이 맞지 않으면 함수 초반에 바로 반환한다.
중첩 `if`문을 피하고 핵심 로직이 가장 바깥에 위치하게 만든다.

```typescript
// ❌ 중첩 구조
function process(user: User | null) {
  if (user) {
    if (user.isActive) {
      if (user.hasPermission) {
        // 핵심 로직
      }
    }
  }
}

// ✅ 얼리 리턴
function process(user: User | null) {
  if (!user) return;
  if (!user.isActive) return;
  if (!user.hasPermission) return;

  // 핵심 로직
}
```

### 적용 기준

- `if-else` 대신 `if + return`으로 작성
- 조건 검증, null 체크, 권한 체크는 함수 상단에 모아서 처리
- 얼리 리턴 후 `else` 블록은 쓰지 않는다

```typescript
// ❌ else 사용
function getLabel(status: string) {
  if (status === 'active') {
    return '활성';
  } else {
    return '비활성';
  }
}

// ✅ 얼리 리턴
function getLabel(status: string) {
  if (status === 'active') return '활성';
  return '비활성';
}
```

## 옵셔널 프로퍼티 (Optional Property)

`| undefined` 유니온 대신 `?` 문법을 사용한다.

```typescript
// ❌
type User = {
  name: string | undefined;
  age: number | undefined;
}

// ✅
type User = {
  name?: string;
  age?: number;
}
```

### 적용 기준

- 값이 없을 수 있는 프로퍼티는 `?`로 표현
- `| undefined`는 쓰지 않는다
- `| null`은 명시적으로 null이 할당될 수 있는 경우에만 사용

## React Query 구조분해 네이밍

`useQuery`, `useMutation` 결과를 구조분해할 때 `data`, `mutate` 등은 반드시 rename한다.
1개만 사용하더라도 예외 없이 적용한다.

```typescript
// ❌
const { data, isPending } = useQuery({ ... })
const { mutate } = useMutation({ ... })

// ✅
const { data: userData, isPending: isUserPending } = useQuery({ ... })
const { mutate: updateUser } = useMutation({ ... })
```

### 적용 기준

- `data` → 데이터 내용을 명시하는 이름으로 rename (예: `userData`, `platformData`)
- `mutate` → 수행하는 동작을 명시하는 이름으로 rename (예: `updateUser`, `deletePost`)
- `mutateAsync` → 동일하게 rename (예: `updateUserAsync`)
- `isLoading`, `isPending`, `isError` 등 상태값도 여러 쿼리가 있을 경우 rename
- 1개만 사용해도 예외 없이 rename
