export function local() {
  const globalThis = {probe: (n: number) => n + 1};
  return globalThis.probe?.(6);
}
