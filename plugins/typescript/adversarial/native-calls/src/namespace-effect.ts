namespace Source {
  export function combine(x: number) { return x; }
  (Source as any).combine = () => 99;
}

// Direct dispatch would return 1. Do not publish that answer if the
// namespace assignment cannot be sequenced at module initialization.
export function nsMethod() { return Source.combine(1); }
