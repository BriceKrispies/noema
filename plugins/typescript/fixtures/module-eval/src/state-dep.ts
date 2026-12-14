// Mutable module state (WG-6979): a `let` cell and a const array mutated in place, driven by top-level
// statements that run in module evaluation order before any function of an importing module runs.
export let counter = 1;

export const log: string[] = [];

export function bump(): void {
  counter += 100;
}

export function get(): number {
  return counter;
}

export function note(s: string): void {
  log.push(s);
}

export function notes(): string {
  return log.join(",");
}

counter += 10;
note("init");
