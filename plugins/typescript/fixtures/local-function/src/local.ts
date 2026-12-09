// Functions and generators declared inside a function body (WG-6641): each is a function of its own, hoisted to the
// start of the body, and captures nothing from the enclosing function.

export function genSum(n: number): number {
  function* range(k: number): Generator<number> {
    for (let i = 0; i < k; i++) {
      yield i;
    }
  }
  let s = 0;
  for (const v of range(n)) {
    s += v;
  }
  return s;
}

export function localAdd(a: number): number {
  return add(a) * 2;
  function add(x: number): number {
    return x + 1;
  }
}
