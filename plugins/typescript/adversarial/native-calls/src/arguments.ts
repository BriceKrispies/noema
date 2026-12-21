// Rest arity, argument count and observable writes must survive dynamic dispatch.
export function restOnly(): number {
  const count = (...values: number[]) => values.length;
  return count() * 100 + count(8) * 10 + count(4, 6, 7);
}

export function restAfterHead(): number {
  const select = (head: number, ...tail: number[]) => head + 10 * tail.length;
  return select(5) + select(6, 4, 1);
}

export function arraySetter(): number {
  const box = {
    saved: 0,
    set value(xs: number[]) { this.saved = xs.length * 10 + xs[0]; },
    get value(): number[] { return [this.saved]; }
  };
  box.value = [7, 8];
  return box.value[0];
}

export function abruptSetter(): number {
  const box = {
    saved: 0,
    set value(x: number) {
      this.saved = x;
      throw 42;
    }
  };
  try { box.value = 9; } catch { return box.saved; }
  return -1;
}

export function mapArity(): number {
  const arity = (...args: unknown[]) => args.length;
  return [10].map(arity)[0];
}

export function reduceArity(): number {
  const arity = (...args: unknown[]) => args.length;
  return [10].reduce(arity, 0);
}
