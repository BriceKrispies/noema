// A constructor group evaluates class factories first, then parameter factories
// in source order. The returned functions run in reverse, after static setup.
export function constructorOrder(): string {
  let trace = "";
  let owner: any;
  const markClass = (tag: string) => {
    trace += tag;
    return (target: any): void => {
      trace += target === owner ? tag : "wrong-owner";
    };
  };
  const markArg = (tag: string) => {
    trace += tag;
    return (target: any, key: any, index: number): any => {
      owner = target;
      trace += key === undefined ? tag + index : "wrong-key";
      // __param discards the return value. It cannot replace the constructor.
      return 17;
    };
  };
  @markClass("A")
  @markClass("B")
  class Item {
    static { trace += "S"; }
    constructor(@markArg("p") @markArg("q") a: number, b: string, @markArg("z") c: boolean) {
      if (a === 5 && b === "ok" && c) trace += "K";
    }
  }
  new Item(5, "ok", true);
  return trace;
}

// The source puts the static method first. The emitted code instead completes
// the entire instance group before evaluating the static group's first factory.
export function methodOrder(): string {
  let trace = "";
  let instanceOwner: any;
  let staticOwner: any;
  const arg = (tag: string) => {
    trace += tag;
    return (target: any, key: any, index: number): void => {
      if (key === "run") instanceOwner = target;
      if (key === "load") staticOwner = target;
      trace += tag + key + index;
    };
  };
  const method = (tag: string) => {
    trace += tag;
    return (target: any, key: any, descriptor: any): void => {
      const owner = key === "run" ? instanceOwner : staticOwner;
      trace += owner === target && descriptor.writable ? tag : "wrong-method";
    };
  };
  class Service {
    @method("S")
    static load(a: string, @arg("s") b: number): number { return a.length + b; }
    @method("I")
    // The erased receiver must not consume a runtime slot or metadata entry.
    run(this: Service, @arg("i") x: number, y: number, @arg("j") z: number): number { return x + y + z; }
  }
  return instanceOwner === Service.prototype && staticOwner === Service ? trace : "wrong-target";
}

// A thrown parameter application skips earlier parameters and the class
// decorator. The surrounding handler sees the static initializer's side effect.
export function parameterThrow(): string {
  let trace = "";
  const visit = (_target: any, _key: any, index: number): void => {
    trace += "p" + index;
    if (index === 1) throw 19;
  };
  const done = (_target: any): void => { trace += "class"; };
  try {
    @done
    class Unused {
      static { trace += "S"; }
      constructor(@visit a: number, @visit b: number) {}
    }
  } catch (error) {
    trace += error === 19 ? "caught" : "wrong-error";
  }
  return trace;
}

// Parameter decoration alone creates a class group. Each factory activation
// retains its own constructor and captures, even across a nested definition.
export function nestedClasses(): string {
  let trace = "";
  const install = (outer: any, _key: any, index: number): void => {
    const inner = (target: any, key: any, slot: number): void => {
      trace += target !== outer && key === undefined ? "i" + slot : "wrong-target";
    };
    class Inner {
      constructor(x: number, @inner y: number) {}
    }
    trace += "o" + index;
  };
  class Outer {
    constructor(@install value: number) {}
  }
  return trace;
}

// With no decorator on either accessor, TypeScript emits no application,
// including no evaluation of the parameter decorator expression.
export function setterOnly(): number {
  let seen = 0;
  const factory = () => { seen++; return (_t: any, _k: any, _i: number) => { seen++; }; };
  class Example { set value(@factory() x: number) {} }
  return seen;
}
