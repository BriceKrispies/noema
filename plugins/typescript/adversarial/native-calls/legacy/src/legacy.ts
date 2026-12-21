// Compile with experimentalDecorators. No explicit constructor, so even
// emitDecoratorMetadata does not generate a design:paramtypes call here.
export function legacyOrder(): string {
  let trace = "";
  const mark = (tag: string) => {
    trace += tag;
    return (target: any, extra?: any): any => {
      trace += extra === undefined ? target.name + tag : "unexpected context";
      return target;
    };
  };
  @mark("A")
  @mark("B")
  class Ordered {
    static { trace += "S"; }
  }
  return trace;
}

// A declaration with no initializer is erased in assignment mode.
export function fieldMode(): number {
  class Child {
    a = 4;
    b!: number;
  }
  return Object.keys(new Child()).length;
}

export function staticSuper(): number {
  class Base {
    value(): number { return 1; }
    static value(): number { return 2; }
  }
  class Derived extends Base {
    static read(): number { return super.value(); }
  }
  return Derived.read();
}
