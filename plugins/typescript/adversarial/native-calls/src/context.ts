// Presence is observable even when none of the supplied functions are called.
// Use "in" as well as typeof to distinguish a missing key from undefined.
export function classContext(): boolean {
  let seen = false;
  const inspect = (_value: any, ctx: any): void => {
    seen = ctx.kind === "class" && typeof ctx.addInitializer === "function"
      && !("access" in ctx) && !("static" in ctx) && !("private" in ctx);
  };
  @inspect
  class Example {}
  return seen;
}

export function methodContext(): boolean {
  let seen = false;
  const inspect = (_value: any, ctx: any): void => {
    const access = ctx.access;
    seen = ctx.kind === "method" && typeof ctx.addInitializer === "function"
      && typeof access.has === "function" && typeof access.get === "function"
      && !("set" in access) && access.has !== access.get;
  };
  class Example {
    @inspect
    read(): number { return 1; }
  }
  return seen;
}

export function fieldContext(): boolean {
  let seen = false;
  const inspect = (_value: any, ctx: any): void => {
    const access = ctx.access;
    seen = ctx.kind === "field" && typeof access.has === "function"
      && typeof access.get === "function" && typeof access.set === "function"
      && access.get !== access.set && access.has !== access.set;
  };
  class Example {
    @inspect
    value = 1;
  }
  return seen;
}

export function setterContext(): boolean {
  let seen = false;
  const inspect = (_value: any, ctx: any): void => {
    const access = ctx.access;
    seen = ctx.kind === "setter" && typeof access.has === "function"
      && typeof access.set === "function" && !("get" in access);
  };
  class Example {
    @inspect
    set value(_v: number) {}
  }
  return seen;
}

// __esDecorate shallow-copies access for each decorator of the same member.
// Each copy retains the original operations, but addInitializer is allocated
// inside the application loop and must be distinct.
export function sharedOperations(): boolean {
  let first: any;
  let seen = false;
  const capture = (_value: any, ctx: any): void => { first = ctx; };
  const compare = (_value: any, ctx: any): void => {
    seen = first !== ctx && first.access !== ctx.access
      && first.access.get === ctx.access.get && first.access.has === ctx.access.has
      && first.addInitializer !== ctx.addInitializer;
  };
  class Example {
    @compare
    @capture
    read(): number { return 1; }
  }
  return seen;
}

// The runtime must refuse unsupported operations even under a catch.
// Treating a missing callback as a catchable TypeError would return -1.
export function contextOperation(): number {
  let count = 0;
  const install = (_value: any, ctx: any): void => {
    ctx.addInitializer(() => { count += 1; });
  };
  try {
    @install
    class Example {}
  } catch {
    return -1;
  }
  return count;
}
