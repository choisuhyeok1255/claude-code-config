---
paths:
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
---

# Props 핸들러 전달 규칙

## 핵심 원칙

자식 컴포넌트에 props를 내려줄 때 `useState`의 setter(`setXxx`) 같은
**상태 변경 함수를 그대로 전달하지 않는다.**
대신 의미가 담긴 핸들러 함수로 감싸서 전달한다.

이유: 자식 컴포넌트가 부모의 상태 구현(`useState` 등)을 알지 못하게 하고,
`onXxxChange` 같은 의미 있는 인터페이스만 노출하기 위함이다 (캡슐화/추상화).

---

## 적용 규칙

- `useState`, `useReducer` 등에서 나온 setter(`setXxx`, `dispatch`)를
  prop으로 직접 넘기지 않는다
- 부모(또는 커스텀 훅)에서 의미 있는 이름의 핸들러로 감싼다
  - 예: `onNameChange`, `onSubmit`, `onToggle`
- 자식은 콜백을 "호출"만 하고, 내부적으로 어떤 상태가 어떻게 바뀌는지는 모른다
- prop 타입도 `Dispatch<SetStateAction<T>>` 같은 구현 종속 타입 대신
  명시적 콜백 시그니처로 선언한다

```tsx
// ❌ setter를 직접 prop으로 전달
const [name, setName] = useState('');
<ChildInput setName={setName} />

// child
type ChildInputProps = {
  setName: Dispatch<SetStateAction<string>>; // 구현 종속 타입
};

// ✅ 의미 있는 핸들러로 감싸서 전달
const [name, setName] = useState('');
const handleNameChange = (value: string) => setName(value);
<ChildInput onNameChange={handleNameChange} />

// child
type ChildInputProps = {
  onNameChange: (value: string) => void; // 의미 있는 콜백 시그니처
};
```

---

## 판단 기준

prop 이름이 `setXxx`이거나, prop 타입이 `Dispatch<SetStateAction<...>>`로
선언되어 있으면 이 규칙 위반으로 보고 핸들러로 감싸는 것을 검토한다.
