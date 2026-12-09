// reduce without an initial value, with a callback that takes the index (WG-6641): the first element starts the fold,
// the callback answers its index for each later element.

export function sumWithIndex(xs: number[]): number {
  return xs.reduce((acc, x, i) => acc + x * (i + 1));
}

export function lastIndexWins(xs: number[]): number {
  return xs.reduce((acc, _x, i) => acc + i * 10);
}

export function plainNoInit(xs: number[]): number {
  return xs.reduce((acc, x) => acc + x);
}

export function operandNoInit(xs: number[]): number {
  return xs.reduce((acc, x) => acc + x) + 0;
}

export function assignNoInit(xs: number[]): number {
  const r = xs.reduce((acc, x) => acc + x);
  return r;
}
