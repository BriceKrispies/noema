// Classes declared inside a function body (WG-6641): the class is a construct of its own; its instances and methods
// are those of the class, and it captures nothing from the function.

export function classIterator(n: number): number {
  class Counter {
    constructor(readonly limit: number) {}

    total(): number {
      return this.limit * 2;
    }
  }
  return new Counter(n).total();
}

export function localPair(a: number, b: number): number {
  class Pair {
    constructor(readonly x: number, readonly y: number) {}

    sum(): number {
      return this.x + this.y;
    }
  }
  return new Pair(a, b).sum() * 10;
}

class ModuleCounter {
  constructor(readonly limit: number) {}

  total(): number {
    return this.limit * 2;
  }
}

export function moduleCounter(n: number): number {
  return new ModuleCounter(n).total();
}
