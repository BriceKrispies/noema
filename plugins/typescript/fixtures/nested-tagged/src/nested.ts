// Tagged templates nested in another expression, in a function that threads the heap (WG-6641): an operand, an argument,
// an array element, and a host property value. The tag is a pure function of this file.

export function tag(s: readonly string[], a: number): number {
  return s.length * 100 + a;
}

export function wrap(x: number): number {
  return x + 1;
}

export function nestedOperand(o: { n: number }, x: number): number {
  o.n = x + 1;
  return tag`a${x}b` + o.n;
}

export function nestedArg(o: { n: number }, x: number): number {
  o.n = x * 2;
  return wrap(tag`q${o.n}`);
}

export function nestedElems(o: { n: number }, x: number): number {
  o.n = x + 3;
  const parts = [tag`e${x}`, tag`f${o.n}`];
  return parts[0] + parts[1];
}
