// Optional chaining (ECMA-262 OptionalChain): a `?.` short-circuits the rest of the chain, not just the next link.
type Node = { a?: { b?: { c: () => number; n: number } | null } | null; f?: (n: number) => number };

export function chainProp(o: Node | undefined): number | undefined {
  return o?.a?.b?.n;
}

// the `.n` after `b` is part of the same chain: a nullish `a` skips it (no TypeError)
export function chainRest(o: Node | undefined): number | undefined {
  return o?.a!.b!.n;
}

export function chainCall(o: Node | undefined): number | undefined {
  return o?.a?.b?.c();
}

export function optCall(f: ((x: number) => number) | undefined, x: number): number | undefined {
  return f?.(x);
}

export function memberCall(o: Node | undefined, x: number): number | undefined {
  return o?.f?.(x);
}

export function elemOpt(a: number[] | undefined, i: number): number | undefined {
  return a?.[i];
}

export function elemChain(a: { v: number[] } | undefined, i: number): number | undefined {
  return a?.v[i];
}

export function deleteOpt(o: { a?: number; b?: number } | undefined): boolean {
  return delete o?.a;
}

export function deleteOptThenRead(o: { a?: number; b?: number } | undefined): number {
  const r = delete o?.a;
  return (r ? 1 : 0) + (o?.b ?? 100);
}

export function nullishThenOpt(s: string | null | undefined): number | undefined {
  return s?.length;
}

class Box {
  peek?: () => number;
  constructor(public n: number) {}
  add(x: number): number {
    return this.n + x;
  }
}

// a call on the receiver of a chain keeps the receiver as `this`
export function boxCall(n: number, absent: boolean): number | undefined {
  const b: Box | undefined = absent ? undefined : new Box(n);
  return b?.add(1);
}

export function boxOptMethod(n: number, absent: boolean): number | undefined {
  const b: Box | undefined = absent ? undefined : new Box(n);
  return b?.add?.(2);
}

// `?.(` on a member that holds no function ends the chain
export function boxPeek(n: number): number | undefined {
  const b = new Box(n);
  return b.peek?.();
}

export function boxPlain(n: number): number {
  const b = new Box(n);
  return b.add(1);
}

// the arguments of a short-circuited call are not evaluated
export function skipArgs(n: number, absent: boolean, start: number): number {
  const b: Box | undefined = absent ? undefined : new Box(n);
  let c = start;
  b?.add(c++);
  return c;
}

// chains in the positions an expression can take
export function inCondition(o: { a?: number } | undefined): number {
  if (o?.a) {
    return 1;
  }
  return 2;
}

export function inCallback(xs: ({ n: number } | undefined)[]): number {
  return xs.map((x) => x?.n ?? -1).reduce((a, b) => a + b, 0);
}

export function inLoop(xs: ({ n: number } | undefined)[]): number {
  let s = 0;
  for (const x of xs) {
    s += x?.n ?? 100;
  }
  return s;
}

export function inTemplate(o: { a?: number } | undefined): string {
  return `v=${o?.a}`;
}

export function withNullish(o: { a?: { b: number } }): number {
  return o.a?.b ?? 7;
}

export function strictUndefined(o: { a?: { b: number } }): boolean {
  return o.a?.b === undefined;
}

type Deep = { d: { e: { n: number } } };
export function deepNonNull(o: Deep | undefined): number | undefined {
  return o?.d.e.n;
}
