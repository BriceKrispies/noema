// The same declaration must yield distinct constructors and prototypes.
function makeType() {
  function keep(value: any, context: any): any {
    if (context.kind !== "class") throw "expected a class";
    return value;
  }
  @keep
  class Widget {
    read(): number { return 7; }
  }
  return Widget;
}

export function freshClass(): boolean {
  return makeType() !== makeType();
}

// A method decorator can replace the method with a closure. Earlier instances
// must retain the closure installed when their own declaration ran.
function makeReader(seed: number) {
  const wrap = (_value: any, context: any): any => {
    const name = context.name;
    return function (): string { return name + "=" + seed; };
  };
  class Reader {
    @wrap
    read(): string { return "original"; }
  }
  return new Reader();
}

export function retainedMethods(): string {
  const a = makeReader(3);
  const b = makeReader(8);
  return a.read() + "/" + b.read() + "/" + a.read();
}

// Factories run top-down, applications bottom-up. A class's own decorators
// run after the member decorators and before the static field and block.
export function evaluationOrder(): string {
  let trace = "";
  const note = (tag: string) => {
    trace += tag;
    return (_v: any, ctx: any): void => { trace += ctx.name + tag; };
  };
  const tick = (tag: string) => { trace += tag; return 1; };
  @note("A")
  @note("B")
  class Ordered {
    @note("C")
    @note("D")
    read(): number { return 0; }
    static value = tick("S");
    static { tick("T"); }
    field = tick("F");
    constructor() { tick("K"); }
  }
  new Ordered();
  new Ordered();
  return trace;
}

// The fields, constructor, method, and getter all close over the same binding.
export function lateMutation(): number {
  let n = 2;
  class Sample {
    first = n;
    constructor() { n += 3; }
    get last(): number { return n; }
    read(): number { return 100 * this.first + this.last; }
  }
  const value = new Sample();
  n += 4;
  return value.read();
}

export function inheritance(): number {
  const step = 7;
  class Base {
    x = step;
    constructor(v: number) { this.x += v; }
    read(): number { return this.x; }
  }
  class Derived extends Base {
    y = this.x * 2;
    constructor() { super(3); }
    read(): number { return super.read() + this.y; }
  }
  const d = new Derived();
  return d instanceof Base && d instanceof Derived ? d.read() : -1;
}

// A failure in evaluation must skip the static initializer and escape to the
// surrounding catch, even when the function returns without constructing.
export function abruptDecorator(): string {
  let trace = "";
  const fail = (_v: any, _c: any): void => { trace += "apply"; throw "stop"; };
  try {
    @fail
    class Unused {
      static { trace += "static"; }
    }
  } catch {
    trace += "caught";
  }
  return trace;
}

function overrideMember(_v: any, _c: any): any {
  return function (): number { return 9; };
}
class DecoratedBase {
  @overrideMember
  read(): number { return 1; }
  @overrideMember
  get count(): number { return 2; }
}
class DecoratedDerived extends DecoratedBase {
  read(): number { return super.read() + super.count; }
}
export function decoratedSuper(): number {
  return new DecoratedDerived().read();
}
