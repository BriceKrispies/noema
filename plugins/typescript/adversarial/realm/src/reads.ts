// The provider can replace the writable global between observations.
export function same() {
  const first = globalThis;
  const second = globalThis;
  return first === second ? 1 : 0;
}
export function abrupt() {
  try {
    const current: unknown = globalThis;
    return current === null ? 0 : 1;
  } catch (e) {
    return e === 7 ? 7 : -1;
  }
}
