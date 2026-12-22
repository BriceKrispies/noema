function pair(n: number): [number, number] { return [n, n + 1]; }
function second(n: number) { return pair(n)[1]; }
export function nestedReturn() { return [2].map(second)[0] === 3; }
function make(v: number) { return {v}; }
function use(x: {v: number}) { return x.v; }
export function checkedResult() {
  const a = {n: 9};
  const alias = a;
  return use(make(a.n)) === 9 && alias === a;
}
const words: Record<string, number> = {null: 1, undefined: 2, true: 3, false: 4, "7": 5};
function read(k: any) { return words[k]; }
export function primitiveKeys() {
  return read(null) === 1 && read(undefined) === 2 && read(true) === 3 &&
    read(false) === 4 && read(7n) === 5;
}
