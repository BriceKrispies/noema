export function sentinel() { return 1; }
export function read() { return Object.hasOwn({x: 1}, 'x'); }

export function replace() {
  const g = globalThis;
  const ctor = g.Object;
  const initial = ctor.hasOwn;
  try {
    ctor.hasOwn = () => false;
    return read();
  } finally {
    ctor.hasOwn = initial;
  }
}
