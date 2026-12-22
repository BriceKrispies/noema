// WG-7341. A definition can be well typed while only some of its
// inputs execute. Exercise both arms through the very same callee.
function pieces(limit: boolean) {
  if (limit) return "a:b".split(/:/, 1).length;
  return "a:b".split(/:/).length;
}

export function ordinarySplit() {
  return pieces(false) === 2;
}

export function limitedSplit() {
  return pieces(true) === 1;
}

// Representing an overridable protocol does not imply the default
// iterator exists. A refusal here must remain visible as incomplete.
export function defaultMatchAll() {
  const matches = "aba".matchAll(/a/g);
  const first = matches.next();
  const second = matches.next();
  return !first.done && !second.done &&
    first.value.index === 0 && second.value.index === 2 && !!matches.next().done;
}

// A class-5 heap reference is a primitive. Its conversion to string
// must throw before RegExpExec gets a chance to invoke exec.
export function primitiveConversion() {
  const token = Symbol("conversion");
  const state = { ordered: "" };
  const input = {
    [Symbol.toPrimitive](hint: string) {
      state.ordered += hint;
      return token;
    },
    valueOf() { state.ordered += "v"; return "x"; }
  };
  const rx = /x/;
  rx.exec = () => { state.ordered += "e"; return null; };
  try {
    rx.test(input as unknown as string);
    return false;
  } catch (e) {
    return e instanceof TypeError && state.ordered === "string";
  }
}

// An incomplete intrinsic table must not masquerade as absence.
export function registryMemberExists() {
  return Reflect.has(Symbol, "keyFor") && typeof Symbol.keyFor === "function";
}

export function registryIdentity() {
  const own = Symbol("k");
  const registered = Symbol.for("k");
  return Symbol.keyFor(registered) === "k" && Symbol.keyFor(own) === undefined;
}

// Distinguish a missing internal-slot implementation from a real
// TypeError. Throwing must precede any attempt to advance the cursor.
export function readOnlyCursor() {
  const rx = /x/g;
  Object.defineProperty(rx, "lastIndex", { writable: false });
  try {
    rx.test("x");
    return false;
  } catch (e) {
    return e instanceof TypeError && rx.lastIndex === 0;
  }
}

// Same answer on a primitive match, different behavior on the very
// next invocation. The original matcher survives a public method write.
export function liveAndOriginal() {
  const rx = /a/g;
  const original = rx.exec;
  const first = rx.test("aa");
  rx.exec = () => null;
  const second = rx.test("aa");
  rx.exec = original;
  const last = rx.test("aa");
  return first && !second && last && rx.lastIndex === 2;
}

// A function may return an object with a deliberately observable
// getter. Its identity is consulted before each look-up, even when
// the final match result is unchanged.
export function borrowedResult() {
  const rx = /a/;
  const state = { reads: 0 };
  const result = {
    0: "a", length: 1, input: "a",
    get index() { state.reads += 1; return 0; }
  };
  rx.exec = () => result as unknown as RegExpExecArray;
  const a = "a".search(rx);
  const b = "a".search(rx);
  return a === 0 && b === 0 && state.reads === 2;
}
