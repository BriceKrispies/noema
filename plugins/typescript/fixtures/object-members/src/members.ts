// Methods and accessors of object literals (WG-6637): a method is a function of the literal, called on it; a getter is
// invoked by a read of its name; a setter-only member is defined and not read. A method of a program interface
// (WG-6976, `ifaceMethod`): the property's function value applied through the invoker on an interface-typed
// receiver that is not a literal bound in place.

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

interface Scaler {
  scale(x: number): number;
}

function makeScaler(k: number): Scaler {
  return {
    scale(x: number): number {
      return x * k;
    },
  };
}

// a method of a program interface, called on the interface-typed receiver a function answers
export function ifaceCall(n: number, k: number): number {
  const s = makeScaler(k);
  return s.scale(n) + s.scale(1);
}

function makeAccessorScaler(k: number): Scaler {
  return {
    get scale(): (x: number) => number {
      return (x: number) => x * k;
    },
  };
}

// negative: the method is reached through a getter, which the invoker's read does not run
// (js.refused.accessor-call at run time)
export function ifaceAccessor(n: number): number {
  return makeAccessorScaler(3).scale(n);
}

// negative: the receiver is a host handle typed as the interface; reading its method is not the
// program object's property (js.refused.property-of-host-value at run time). The function threads
// the heap (it builds a scaler), so the call goes through the invoker.
export function ifaceHost(s: Scaler, n: number): number {
  const local = makeScaler(2).scale(0);
  return s.scale(n) + local;
}
