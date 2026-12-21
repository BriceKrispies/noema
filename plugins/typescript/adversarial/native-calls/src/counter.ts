export let count = 3;

export function write(value: number): void {
  count = value;
}

export function addFrom(read: () => number): number {
  // The read of the old count must precede the callback's write.
  count += read();
  return count;
}

export function standalone(): number {
  return count;
}

export enum Mode {
  Idle = 1,
  Pending = 1 << 3,
  Ready,
}
