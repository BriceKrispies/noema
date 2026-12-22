const snapshot: unknown = globalThis;
export function capture() {
  return snapshot === globalThis ? 1 : 0;
}
