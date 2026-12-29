---
paths:
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
---

# useEffect 기명 함수 컨벤션

## 핵심 원칙

`useEffect`를 볼 때 **그 effect가 무슨 기능을 하는지 이름만으로 파악**되게 한다.

effect 콜백 내부 로직을 익명으로 바로 나열하지 말고,
의미 있는 이름의 **기명 함수로 정의한 뒤 호출**한다.
함수 이름이 의도를 설명하므로 별도 주석이 필요 없어진다.

```tsx
// ❌ 익명 로직 + 주석으로 설명
useEffect(() => {
  // 편집 모드 진입 시 폼 초기화
  setName('');
  setEmail('');
}, [isEditing]);

// ✅ 기명 함수로 의도 표현 (주석 불필요)
useEffect(() => {
  const resetFormOnEdit = () => {
    setName('');
    setEmail('');
  };
  resetFormOnEdit();
}, [isEditing]);
```

---

## 적용 강도

effect 본문이 **2줄 이상이거나, "무슨 작업"이라고 이름 붙일 수 있는 의미 단위**일 때 기명 함수로 감싼다.

기명 함수의 목적(주석 없이 의도 표현)이 실제로 효과를 내는 구간에만 적용한다.
한 줄짜리까지 강제하면 보일러플레이트만 늘고 가독성이 떨어지므로 적용하지 않는다.

```tsx
// ✅ 2줄 이상 → 기명 함수로 감싼다
useEffect(() => {
  const initDashboard = () => {
    loadWidgets();
    restoreLayout();
    trackVisit();
  };
  initDashboard();
}, []);
```

---

## 예외 (감싸지 않는다)

아래는 이미 의도가 드러나거나 감쌀 이득이 없으므로 그대로 둔다.

- **단일 setter / 한 줄 호출** — `setVisible(true)`, `setOpen(false)` 등

  ```tsx
  // ✅ 한 줄은 그대로
  useEffect(() => {
    setVisible(true);
  }, []);
  ```

- **이미 명명된 함수 1개만 호출하는 effect** — 함수 이름이 이미 의도를 설명함

  ```tsx
  // ✅ 이미 이름이 드러나므로 그대로
  useEffect(() => {
    syncScroll();
  }, [scrollTop]);
  ```

---

## cleanup 함수

`return () => {...}` cleanup도 본문과 **동일 기준**을 적용한다.
2줄 이상이거나 의미 단위면 기명 함수로 감싼 뒤 반환한다.

```tsx
// ✅ cleanup도 2줄 이상이면 기명 함수
useEffect(() => {
  const subscribeEvents = () => {
    window.addEventListener('resize', handleResize);
    window.addEventListener('scroll', handleScroll);
  };
  subscribeEvents();

  const unsubscribeEvents = () => {
    window.removeEventListener('resize', handleResize);
    window.removeEventListener('scroll', handleScroll);
  };
  return unsubscribeEvents;
}, []);
```

---

## 함수 정의 위치

기명 함수는 **effect 콜백 내부에 정의한 뒤 호출**하는 것을 표준으로 한다.

- effect 전용 로직이 컴포넌트 본문으로 새지 않는다
- 함수가 deps에 끌려 들어가는 문제를 피한다

```tsx
// ✅ effect 콜백 내부에 정의 후 호출
useEffect(() => {
  const fetchAndStore = () => {
    const cached = readCache(key);
    setData(cached);
  };
  fetchAndStore();
}, [key]);
```

단, **같은 로직이 2개 이상 effect/컴포넌트에서 재사용**될 때는 effect 밖(컴포넌트 본문·커스텀 훅·utils)으로 올린다.
이 경우의 분리 기준은 [[logic-separation]]을 따른다.

---

## 판단 기준

- effect를 읽는 사람이 **이름만으로 무슨 기능인지** 알 수 있는가 → 이게 최우선 목적
- 본문이 2줄 이상인가 / 의미 단위로 이름 붙일 수 있는가 → 감싼다
- 단일 호출·한 줄 setter·이미 명명된 함수 1개 호출인가 → 예외
- 2곳 이상에서 재사용되는가 → effect 밖으로 분리 ([[logic-separation]])
