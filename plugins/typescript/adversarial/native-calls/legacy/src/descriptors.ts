// The first application mutates the descriptor without returning it. The
// second must see that mutation, then replace the method with a different one.
export function descriptorChain(): number {
  const patch = (_owner: any, _key: any, descriptor: any): void => {
    descriptor.enumerable = true;
    descriptor.value = function (): number { return 7; };
  };
  const replace = (_owner: any, _key: any, descriptor: any): any => {
    const prior = descriptor.value;
    const bonus = descriptor.enumerable ? 10 : 0;
    return { value: function (): number { return bonus + prior(); } };
  };
  class Example {
    @replace
    @patch
    read(): number { return 1; }
  }
  return new Example().read();
}

// The inherited static replacement must receive the class at the call site.
export function inheritedStatic(): number {
  const wrap = (_owner: any, _key: any, _descriptor: any): any => {
    return { value: function (this: any, step: number): number { return this.seed + step; } };
  };
  class Base {
    static seed = 4;
    @wrap
    static read(step: number): number { return step; }
  }
  class Child extends Base {
    static seed = 12;
  }
  return 100 * Base.read(2) + Child.read(3);
}

// The setter parameter belongs to the same decoration group as the getter.
// Supplying only a replacement get must leave the existing set in place.
export function accessorPair(): number {
  let mark = 0;
  const slot = (_owner: any, key: any, index: number): void => {
    if (key === "amount") mark = index + 1;
  };
  const replace = (_owner: any, _key: any, descriptor: any): any => {
    const bonus = descriptor.set !== undefined ? mark * 10 : -100;
    return { get: function (this: any): number { return this.saved + bonus; } };
  };
  class Meter {
    saved = 0;
    @replace
    get amount(): number { return this.saved; }
    set amount(@slot n: number) { this.saved = 2 * n; }
  }
  const meter = new Meter();
  meter.amount = 6;
  return meter.amount;
}

// Field decorators receive the prototype (or the constructor), a property
// name and undefined. They do not see an instance's initializer as a value.
export function fieldTargets(): string {
  let trace = "";
  let owner: any;
  let prototype: any;
  const field = (target: any, key: any, descriptor?: any): void => {
    if (key === "first") prototype = target;
    else owner = target;
    trace += descriptor === undefined ? key : "wrong-descriptor";
  };
  class Fields {
    @field static second = 5;
    @field first = 6;
  }
  if (owner !== Fields || prototype !== Fields.prototype) return "wrong-target";
  return trace + Fields.second + new Fields().first;
}

// A replacement descriptor can change the property's kind. Returning the
// original getter's value instead of rejecting unsupported dispatch is wrong.
export function changedKind(): number {
  const asData = (_owner: any, _key: any, _desc: any): any => ({ value: 42 });
  class Example {
    @asData
    get answer(): number { return 1; }
  }
  return new Example().answer;
}

// ToPropertyDescriptor reads the replacement object's attributes. Replaying
// this as a plain record would discard a thrown completion.
export function descriptorGetter(): number {
  const asAccessor = (_owner: any, _key: any, _desc: any): any => ({
    get value(): never { throw 7; }
  });
  class Example {
    @asAccessor
    read(): number { return 1; }
  }
  return new Example().read();
}
