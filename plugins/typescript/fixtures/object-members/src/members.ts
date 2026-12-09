// Methods and accessors of object literals (WG-6637): a method is a function of the literal, called on it; a getter is
// invoked by a read of its name; a setter-only member is defined and not read.

export function getterValue(n: number): number {
  const o = {
    get v(): number {
      return n * 2;
    },
  };
  return o.v;
}

export function methodTwice(n: number): number {
  const o = {
    twice(x: number): number {
      return x * 2;
    },
  };
  return o.twice(n);
}

export function methodCaptures(n: number, k: number): number {
  const o = {
    add(x: number): number {
      return x + n + k;
    },
  };
  return o.add(1) + o.add(2);
}

export function dataAndMethod(n: number): number {
  const o = {
    a: n,
    twice(): number {
      return 2 * n;
    },
  };
  return o.a + o.twice();
}

export function setterOnly(n: number): number {
  const o = {
    set w(x: number) {
      const y = x + 1;
    },
  };
  return n;
}
