// Definite-assignment assertion `let y!: T`: the `!` is type-only and erased.
export function definite(x: number): number {
  let y!: number;
  y = x + 1;
  return y;
}
