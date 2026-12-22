export function interceptAppend() {
  const a: number[] = [];
  const log = {x: 0};
  const proto = Array.prototype;
  const oldLength = proto.length;
  function install() {
    Object.defineProperty(proto, "0", {
      configurable: true,
      set(this: unknown, v: number) { log.x = this === a ? v : -1; }
    });
    return 8;
  }
  try {
    const n = a.push(install());
    return n === 1 && a.length === 1 && log.x === 8 && !Object.hasOwn(a, 0);
  } finally {
    Reflect.deleteProperty(proto, "0");
    proto.length = oldLength;
  }
}
export function refreshAppendLength() {
  const a: number[] = [3];
  function first() { a.push(4); return 5; }
  a.push(first(), 6);
  return a.length === 4 && a[1] === 4 && a[2] === 5 && a[3] === 6;
}
export function stopAppend() {
  const a: number[] = [];
  const token = {};
  Object.defineProperty(a, "1", {configurable: true, set() { throw token; }});
  a.length = 0;
  const p = Array.prototype;
  const old = p.length;
  try {
    Object.defineProperty(p, "1", {configurable: true, set() { throw token; }});
    a.push(7, 8, 9);
  } catch (e) {
    return token === e && a.length === 1 && a[0] === 7 && !Object.hasOwn(a, 1);
  } finally {
    Reflect.deleteProperty(p, "1");
    p.length = old;
  }
  return false;
}
