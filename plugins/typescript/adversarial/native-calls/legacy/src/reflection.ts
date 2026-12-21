// The emitted parameter list erases TypeScript's explicit this. A default
// ends the counted prefix for both an ordinary method and the constructor.
export function methodReflection(): string {
  let seen = "";
  const inspect = (_owner: any, _key: string, descriptor: any): void => {
    seen = descriptor.value.name + ":" + descriptor.value.length;
  };
  class Counter {
    constructor(a: number, b: number, c = 3) {}
    @inspect
    add(this: Counter, a: number, b = 1): number { return a + b; }
  }
  return seen + ":" + Counter.length;
}

// The call reference is captured before its arguments replace the method.
// A derived constructor can then shadow the inherited static method.
export function staticReference(): number {
  const observe = (_owner: any, _key: string, _descriptor: any): void => {};
  class Base {
    @observe
    static read(n: number): number { return 1; }
  }
  class Child extends Base {}
  const change = (): number => {
    Base.read = (n: number): number => 9;
    return 0;
  };
  const first = Base.read(change());
  Child.read = (n: number): number => 7;
  return 100 * first + 10 * Base.read(0) + Child.read(0);
}
