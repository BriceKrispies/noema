// A symbol is a primitive even when the native implementation stores its
// identity on the heap. ToString must throw without consulting valueOf.
export function symbolFromToString() {
  const trace = { value: "" };
  const token = Symbol("x");
  const input = {
    toString() { trace.value += "s"; return token; },
    valueOf() { trace.value += "v"; return "a"; },
  };
  try {
    /a/.test(input as unknown as string);
    return false;
  } catch (e) {
    return e instanceof TypeError && trace.value === "s";
  }
}

// The original input object is a non-primitive, so its valueOf is needed.
export function ordinaryConversionControl() {
  const trace = { value: "" };
  const input = {
    toString() { trace.value += "s"; return {}; },
    valueOf() { trace.value += "v"; return "a"; },
  };
  return /a/.test(input as unknown as string) && trace.value === "sv";
}

// The input conversion throws before RegExpExec can read the exec getter.
export function conversionAbortsLookup() {
  const trace = { value: "" };
  const token = Symbol("abort");
  const rx = /a/;
  Object.defineProperty(rx, "exec", {
    get() { trace.value += "e"; return () => null; },
  });
  const input = {
    [Symbol.toPrimitive](hint: string) { trace.value += hint; throw token; },
  };
  try {
    rx.test(input as unknown as string);
    return false;
  } catch (e) {
    return e === token && trace.value === "string";
  }
}

// The result is "a" even if a compiler skips the protocol lookup, calls
// a cached intrinsic or invokes a callback after the wrong conversion.
export function replacementEffects() {
  const trace = { value: "" };
  const rx = /a/;
  const replacement = {
    [Symbol.toPrimitive](hint: string) { trace.value += hint; return "a"; },
  };
  Object.defineProperty(rx, Symbol.replace, {
    get() {
      trace.value += "g";
      return function (this: RegExp, input: string, raw: unknown) {
        if (this === rx && raw === replacement) trace.value += "r";
        return input;
      };
    },
  });
  const answer = "a".replace(rx, (trace.value += "a", replacement as unknown as string));
  return answer === "a" && trace.value === "agr";
}

// RegExp.prototype[Symbol.search] restores the saved lastIndex before
// reading the result's index, including when that getter throws.
export function searchResultThrow() {
  const rx = /a/g;
  rx.lastIndex = 5;
  const trace = { value: 0 };
  const marker = {};
  Reflect.set(rx, "exec", () => {
    rx.lastIndex = 3;
    return { get index() { trace.value = rx.lastIndex; throw marker; } };
  });
  try {
    "a".search(rx);
    return false;
  } catch (e) {
    return e === marker && trace.value === 5 && rx.lastIndex === 5;
  }
}

// A non-callable @@search is a language exception. Its argument runs
// once before GetMethod, and the matcher's own exec must never run.
export function nonCallableProtocol() {
  const trace = { value: "" };
  const rx = /a/;
  Reflect.set(rx, "exec", () => { trace.value += "e"; return null; });
  Object.defineProperty(rx, Symbol.search, {
    get() { trace.value += "g"; return 7; },
  });
  try {
    "a".search((trace.value += "a", rx));
    return false;
  } catch (e) {
    return e instanceof TypeError && trace.value === "ag";
  }
}

// A failed lookup suppresses both the callback and the creation of a
// registry entry. The sentinel keeps its exact identity through finally.
export function registryConversionThrow() {
  const trace = { value: "" };
  const marker = Symbol("stop");
  const key = {
    get toString() { trace.value += "g"; throw marker; },
    valueOf() { trace.value += "v"; return "anything"; },
  };
  try {
    try {
      Symbol.for((trace.value += "a", key as unknown as string));
      trace.value += "x";
    } finally {
      trace.value += "f";
    }
  } catch (e) {
    return e === marker && trace.value === "agf";
  }
  return false;
}

// GetValue on the computed target occurs before the divisor is evaluated.
// Division by zero must retain the effects so far and skip the setter.
export function abruptCompound() {
  const trace = { value: "" };
  const obj = {
    get value() { trace.value += "g"; return 9n; },
    set value(v: bigint) { trace.value += "s"; },
  };
  try {
    obj[(trace.value += "k", "value")] /= (trace.value += "d", 0n);
    trace.value += "x";
  } catch (e) {
    trace.value += e instanceof RangeError ? "c" : "?";
  } finally {
    trace.value += "f";
  }
  return trace.value === "kgdcf";
}

// Division succeeds, then PutValue throws. Returning the calculated
// value before invoking the setter would incorrectly skip the handler.
export function setterAfterDivision() {
  const trace = { value: "" };
  const marker = {};
  const obj = {
    get value() { trace.value += "g"; return 9n; },
    set value(v: bigint) { trace.value += v === 3n ? "s" : "?"; throw marker; },
  };
  try {
    obj.value /= (trace.value += "d", 3n);
    return false;
  } catch (e) {
    return e === marker && trace.value === "gds";
  }
}

// Even with an already-zero divisor, evaluating the left operand is
// required. A throw from that getter supersedes the arithmetic error.
export function abruptDividend() {
  const trace = { value: "" };
  const marker = Symbol("first");
  const obj = { get value(): bigint { trace.value += "g"; throw marker; } };
  try {
    const ignored = obj.value % (trace.value += "d", 0n);
    return ignored === 0n;
  } catch (e) {
    return e === marker && trace.value === "g";
  }
}
