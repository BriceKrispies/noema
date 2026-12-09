// Var hoisting and trailing spread (WG-6634c). A `var` is bound to undefined from the start of its function; a read
// before its declaration gives undefined. A spread of an array as the last argument fills the parameters after the
// fixed ones: elements past the end are undefined, extra elements are ignored.

export function readBefore(n: number): number | undefined {
  const before = h;
  var h: number | undefined = n + 1;
  return before;
}

export function varInLoop(n: number): number | undefined {
  for (let i = 0; i < n; i++) {
    var last: number | undefined = i * 10;
  }
  return last;
}

export function redeclared(n: number): number {
  var x = n;
  var x = x + 1;
  return x;
}

export function inBlock(n: number): number | undefined {
  if (n > 0) {
    var inner: number | undefined = n * 2;
  }
  return inner;
}

export function pack(a: number, b?: number, c?: number): number {
  return a * 1000 + (b === undefined ? 100 : b * 10) + (c === undefined ? 1 : c);
}

export function spreadInto(xs: [number, number?, number?]): number {
  return pack(...xs);
}

export function arraySpread(xs: number[]): number[] {
  return [...xs, 9];
}

export function spreadMiddle(xs: [number, number?]): number {
  return pack(...xs, 7);
}
