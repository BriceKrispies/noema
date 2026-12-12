// Functions declared in a function body that use bindings of the functions around them (WG-6752): each is a closure over
// those bindings, made when its declaration runs. Nothing refers to it before that, and what it captures is declared
// before it, so the hoisting of the declaration is not observable.

export function counter(n: number): number {
  let total = 0;
  function add(k: number): void {
    total += k;
  }
  for (let i = 1; i <= n; i++) {
    add(i);
  }
  return total;
}

export function logged(): string {
  let log: string[] = [];
  const base = 'x';
  function reset(tag: string): void {
    log = [base + tag];
  }
  reset('a');
  log.push('b');
  const run = (f: () => void) => f();
  run(() => reset('c'));
  return log.join(',');
}

export function viaIife(n: number): number {
  return (function () {
    let seen = 0;
    function bump(k: number): number {
      seen = seen + k;
      return seen;
    }
    const steps = [1, 2, 3].map((v) => bump(v * n));
    return steps[2] + seen;
  })();
}

export function chain(x: number): number {
  const m = 2;
  function dbl(v: number): number {
    return v * m;
  }
  function quad(v: number): number {
    return dbl(dbl(v));
  }
  return quad(x);
}

// negative: the function is called before its declaration, so its hoisting is observable; it is not made a closure and
// its capture of `n` stays refused by name
export function early(n: number): number {
  const r = plusOne();
  function plusOne(): number {
    return n + 1;
  }
  return r;
}
