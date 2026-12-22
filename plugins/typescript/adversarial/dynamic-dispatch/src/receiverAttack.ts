// Every example is independent. Only local objects get new prototypes or
// descriptors, so even an abrupt completion leaves the ambient realm intact.
export function receiverControl() {
  const rx = /x/g;
  const d = Object.getOwnPropertyDescriptor(rx, "lastIndex");
  return d !== undefined && d.value === 0 && d.writable === true &&
    d.enumerable === false && d.configurable === false &&
    Reflect.getPrototypeOf(rx) === RegExp.prototype &&
    rx.test("x") && rx.lastIndex === 1;
}

// All three candidate implementations return true. The only evidence of
// incorrect lookup order or lost this is the trace, including the next call.
export function inheritedCallOrder() {
  const rx = /x/;
  const log = { value: "" };
  const next = {
    test() { log.value += "n"; return true; },
  };
  const parent = {
    get test() {
      log.value += (this as unknown) === rx ? "g" : "G";
      return function(this: unknown, _s: string) {
        log.value += this === rx ? "c" : "C";
        return true;
      };
    },
  };
  Reflect.setPrototypeOf(rx, parent);
  const first = rx.test((log.value += "a", Reflect.setPrototypeOf(rx, next), "x"));
  const second = rx.test("x");
  return first && second && log.value === "gacn";
}

// The method on the prototype receives the instance even when the getter
// is installed on an intermediate prototype. Internal RegExpExec must walk it.
export function inheritedExec() {
  const rx = /x/;
  const log = { value: "" };
  const parent = {
    get exec() {
      log.value += (this as unknown) === rx ? "g" : "G";
      return function(this: unknown, _s: string) {
        log.value += this === rx ? "c" : "C";
        return null;
      };
    },
  };
  Reflect.setPrototypeOf(parent, RegExp.prototype);
  Reflect.setPrototypeOf(rx, parent);
  return !rx.test("z") && log.value === "gc";
}

// On throw, the argument must not run. Observe the thrown object by identity.
export function getterThrowsBeforeArgument() {
  const rx = /x/;
  const token = {};
  const log = { value: "" };
  Reflect.setPrototypeOf(rx, {
    get test(): never { log.value += "g"; throw token; },
  });
  try {
    rx.test((log.value += "a", "x"));
    return false;
  } catch (error) {
    return error === token && log.value === "g";
  }
}

// A reference's base is distinct from its property owner. The setter may
// be inherited from the same descriptor, yet Reflect.set can supply a third
// receiver. The object addressed by the Symbol key must remain unchanged.
export function reflectedSymbolReceiver() {
  const key = Symbol("slot");
  const receiver = { n: 1 };
  const log = { value: "" };
  const owner = {
    get [key]() { log.value += "g"; return (this as unknown as {n: number}).n; },
    set [key](v: number) { log.value += "s"; (this as unknown as {n: number}).n = v; },
  };
  const child = { n: 2 };
  Reflect.setPrototypeOf(child, owner);
  const ok = Reflect.set(child, key, 7, receiver);
  const n = Reflect.get(child, key, receiver);
  return ok && n === 7 && receiver.n === 7 && child.n === 2 && log.value === "sg";
}

// A heap index used to represent a symbol cannot make it an object.
export function primitiveIsNotReflectTarget() {
  const s = Symbol("x");
  try {
    Reflect.get(s as unknown as object, "description");
    return false;
  } catch (error) {
    return error instanceof TypeError;
  }
}

// Lookup through a child of the global constructor must retain the child
// receiver. The getter selects different callbacks for the two receivers.
export function registryReceiver() {
  const child = {};
  const original = Symbol.for;
  const log = { value: "" };
  const owner = {
    get for() {
      log.value += this === child ? "g" : "G";
      return function(this: unknown, name: string) {
        log.value += this === child ? "c" : "C";
        return original(name);
      };
    },
  };
  Reflect.setPrototypeOf(owner, Symbol);
  Reflect.setPrototypeOf(child, owner);
  const result = (child as SymbolConstructor).for("receiver");
  return result === original("receiver") && log.value === "gc";
}

// Missing intrinsic descriptors cannot be reported as absent.
export function inheritedSource() {
  const rx = /xy/;
  return Reflect.has(rx, "source") && Reflect.get(rx, "source") === "xy" &&
    !Reflect.set(rx, "source", "changed") && rx.source === "xy";
}

// The matcher payload, including its brand and flags, is never a JS key.
export function matcherNotEnumerable() {
  const keys = Reflect.ownKeys(/x/g);
  return keys.length === 1 && keys[0] === "lastIndex";
}

// An inherited accessor with no setter rejects a write. A strict assignment
// throws; the corresponding Reflect operation simply returns false.
export function readonlyInheritedFlag() {
  const rx = /x/g;
  if (Reflect.set(rx, "global", false)) return false;
  try {
    (rx as unknown as {global: boolean}).global = false;
    return false;
  } catch (error) {
    return error instanceof TypeError && rx.global;
  }
}
