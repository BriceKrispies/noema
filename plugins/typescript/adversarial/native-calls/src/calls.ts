// A cycle crosses a declared function and a pair of static methods.
function decide(n: number): number {
  return n === 0 ? 7 : Parity.odd(n - 1);
}

class Parity {
  static odd(n: number): number {
    return n === 0 ? 3 : Parity.even(n - 1);
  }

  static even(n: number): number {
    return decide(n);
  }
}

export function recursiveCalls(): number {
  return 10 * decide(4) + decide(5);
}

class Base {
  scale = 4;

  get factor(): number {
    return this.scale;
  }

  combine(head: number, ...tail: number[]): number {
    return this.scale * head + tail.length;
  }

  static weight(...values: number[]): number {
    return values.length;
  }
}

class Derived extends Base {
  read(): number {
    this.scale = 6;
    return super.combine(10, 1, 2) + super.combine(2) + super.factor;
  }
}

export function memberArguments(): number {
  return new Derived().read() + Derived.weight(8, 9, 10) + Base.weight();
}

function applyTwice(f: (n: number) => number, n: number): number {
  return f(f(n));
}

// Capture a value, call back through a heap function, and re-enter the cycle.
export function independentClosure(): number {
  const offset = 1;
  const step = (n: number) => decide(n + offset);
  return applyTwice(step, 2);
}
