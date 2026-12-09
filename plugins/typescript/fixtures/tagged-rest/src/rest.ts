// A tagged template whose tag takes a rest parameter (WG-6641): the substitutions are the rest array.

function tag(strings: TemplateStringsArray, ...vals: number[]): number {
  let sum = 0;
  for (const v of vals) {
    sum += v;
  }
  return strings.length * 1000 + sum;
}

export function useRest(x: number): number {
  return tag`a${x}b${x + 1}c`;
}

export function usePlainRest(): number {
  return tag`z`;
}

export function useRestHeap(o: { n: number }, x: number): number {
  o.n = x;
  const r = tag`h${x}`;
  return r + o.n;
}
