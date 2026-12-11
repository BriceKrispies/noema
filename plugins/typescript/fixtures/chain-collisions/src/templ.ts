// Tagged templates with a callee that is any expression, and the template object cached per site (ECMA-262 GetTemplateObject).
export function sum(s: readonly string[], ...v: number[]): number {
  return s.length * 100 + v.reduce((a, b) => a + b, 0);
}

export function viaMember(x: number): number {
  const t = { tag: sum };
  return t.tag`a${x}b${x}c`;
}

export function viaParenthesised(x: number): number {
  return (sum)`a${x}`;
}

export function viaClosure(x: number): number {
  const k = (s: readonly string[], n: number): number => s[0].length + n;
  return k`abc${x}`;
}

export function viaCall(x: number): number {
  const pick = (): typeof sum => sum;
  return pick()`p${x}`;
}

function id(s: readonly string[], ..._v: number[]): readonly string[] {
  return s;
}

// one site, evaluated twice: the same template object
export function sameSite(): boolean {
  const f = (): readonly string[] => id`x${1}y`;
  return f() === f();
}

// two sites with the same text: two template objects
export function twoSites(): boolean {
  return id`x` === id`x`;
}

export function rawStrings(): number {
  const r = (s: TemplateStringsArray): number => s.raw[0].length * 10 + s[0].length;
  return r`a\nb`;
}
