// With experimentalDecorators and emitDecoratorMetadata the emitted helper
// probes Reflect.metadata and may call it before applying the decorator.
// Running just the class decorator would lose that observation.
function keep(target: any): any { return target; }
export function metadataBoundary(): number {
  @keep
  class Explicit {
    constructor(public x: number) {}
  }
  return new Explicit(4).x;
}

// A class reference in a signature is a value, a structural interface erases
// to Object, and an array erases to Array regardless of its element type.
interface Shape { label: string; }

export function mixedTypes(): string {
  class Token {}
  @keep
  class Mixed {
    constructor(n: number, s: string, ok: boolean, token: Token, shape: Shape, list: Token[]) {}
  }
  return Mixed.name;
}

// Observe the three separate metadata factories. Their decorators must run
// in reverse order and receive the same owner, key and method descriptor.
export function methodMetadata(): number {
  const keepMethod = (_owner: any, _key: any, descriptor: any): any => descriptor;
  class Convert {
    @keepMethod
    run(s: string, ok: boolean): number { return ok ? s.length : 0; }
  }
  return new Convert().run("test", true);
}

// A thrown result from the installed metadata decorator is an abrupt
// completion of __decorate. A factory throw is earlier, before the probe
// for Reflect.decorate. Both skip the class decorator and constructor.
export function abruptMetadata(): string {
  let trace = "";
  const finish = (_target: any): void => { trace += "applied"; };
  try {
    @finish
    class Example {
      static { trace += "S"; }
      constructor(value: number) { trace += "K"; }
    }
    new Example(5);
  } catch (error) {
    trace += error === 42 ? "caught" : "wrong-error";
  }
  return trace;
}

// The group has no synthesized metadata because its constructor is implicit.
// Replacing the original class with another constructor must never silently
// use the unevaluated original when the replacement is unsupported.
export function replacementBoundary(): number {
  class Other {
    read(): number { return 2; }
  }
  const replace = (_target: any): any => Other;
  @replace
  class Original {
    read(): number { return 1; }
  }
  return new Original().read();
}
