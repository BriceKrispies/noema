export function label(value: number): string;
export function label(value: string): readonly [string];
export function label(value: number | string): string | readonly [string] {
  return typeof value === "number" ? "u" + value : [value.trim()];
}

export function fold<A, B>(items: readonly A[], seed: B, step: (state: B, item: A) => B): B {
  let state = seed;
  for (const item of items) state = step(state, item);
  return state;
}

export function scaled(factor: number): (units: number) => number {
  return units => units * factor;
}
