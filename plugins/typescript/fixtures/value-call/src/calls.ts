// Calls of a function value that is neither a name nor a member (WG-6752): an immediately invoked function, a call of what
// a call answers, a function chosen by `?:` or `||`, under parentheses and `!`. The callee is evaluated before the
// arguments.

export function iife(n: number): number {
  let seen = 0;
  const r = (function (k: number) {
    seen = k * 2;
    return k + 1;
  })(n);
  return r * 100 + seen;
}

export function arrowIife(a: number, b: number): number {
  return ((x: number, y: number) => x * 10 + y)(a, b);
}

function adder(k: number): (x: number) => number {
  return (x: number) => x + k;
}

export function curried(a: number, b: number): number {
  return adder(a)(b);
}

export function chosen(flag: boolean, x: number): number {
  const dbl = (v: number) => v * 2;
  const neg = (v: number) => -v;
  return (flag ? dbl : neg)(x);
}

export function orElse(x: number): number {
  const none: ((v: number) => number) | undefined = undefined;
  return (none || ((v: number) => v + 7))(x);
}

function table(): Map<string, (v: number) => number> {
  const m = new Map<string, (v: number) => number>();
  m.set('sq', (v: number) => v * v);
  return m;
}

export function nonNull(x: number): number {
  return table().get('sq')!(x);
}

export function order(): string {
  let log = '';
  const pick = () => {
    log += 'c';
    return (s: string) => log + s;
  };
  const arg = () => {
    log += 'a';
    return '!';
  };
  return pick()(arg());
}
