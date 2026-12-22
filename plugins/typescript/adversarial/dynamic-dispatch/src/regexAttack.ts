// Every mutation targets a fresh instance. Cases can run in any order.
export function cursorControl() {
  const rx = /a/g;
  const other = /a/g;
  rx.lastIndex = 1;
  const hit = rx.exec("aba");
  const end = rx.lastIndex;
  return hit !== null && hit.index === 2 && end === 3 && !rx.test("aba") &&
    rx.lastIndex === 0 && other.lastIndex === 0 && rx !== other;
}

export function stickyMiss() {
  const rx = /a/y;
  rx.lastIndex = 1;
  return !rx.test("aba") && rx.lastIndex === 0;
}

export function namedResult() {
  const hit = /(?<x>a)/.exec("a");
  return hit !== null && hit.groups !== undefined && hit.groups.x === "a";
}

export function namedSubstitution() {
  return "a".replace(/(?<x>a)/, "[$<x>]") === "[a]";
}

export function publicSource() {
  const rx = /a/g;
  return rx.source === "a" && rx.flags === "g";
}

export function execBeforeArgument() {
  const rx = /a/g;
  // The inner write replaces the next call's method, not the current one.
  const hit = rx.exec((Reflect.set(rx, "exec", () => null), "a"));
  return hit !== null && rx.lastIndex === 1 && rx.exec("a") === null;
}

export function testAfterArgument() {
  const rx = /a/;
  // test was acquired before the write, but RegExpExec reads exec later.
  return !rx.test((Reflect.set(rx, "exec", () => null), "a"));
}

export function nonCallableExec() {
  const rx = /a/g;
  Reflect.set(rx, "exec", 1);
  return rx.test("a") && rx.lastIndex === 1;
}

export function primitiveExecResult() {
  const rx = /a/;
  Reflect.set(rx, "exec", () => false);
  try {
    rx.test("a");
    return false;
  } catch (e) {
    return e instanceof TypeError;
  }
}

export function searchRestore() {
  const rx = /a/g;
  rx.lastIndex = -0;
  let calls = 0;
  Reflect.set(rx, "exec", function (this: RegExp) {
    if (this === rx && Object.is(this.lastIndex, 0)) calls++;
    this.lastIndex = 6;
    return null;
  });
  return "a".search(rx) === -1 && calls === 1 && Object.is(rx.lastIndex, -0);
}

export function abruptSearch() {
  const rx = /a/g;
  rx.lastIndex = 4;
  const marker = {};
  Reflect.set(rx, "exec", function (this: RegExp) {
    this.lastIndex = 7;
    throw marker;
  });
  try {
    "a".search(rx);
    return false;
  } catch (e) {
    return e === marker && rx.lastIndex === 7;
  }
}

export function replacementLookup() {
  const rx = /a/;
  const order: string[] = [];
  Object.defineProperty(rx, Symbol.replace, {
    get() {
      order.push("get");
      return function (this: RegExp, input: string, replacement: string) {
        if (this === rx) order.push(input);
        return replacement;
      };
    },
  });
  // An ordinary replacement returns "b" too. The trace distinguishes it.
  const result = "a".replace(rx, (order.push("arg"), "b"));
  return result === "b" && order.join(",") === "arg,get,a";
}

export function matchOverride() {
  const rx = /a/g;
  const saved = ["a"];
  rx.lastIndex = 9;
  Reflect.set(rx, Symbol.match, function (this: RegExp, s: string) {
    return this === rx && s === "a" ? saved : null;
  });
  return "a".match(rx) === saved && rx.lastIndex === 9;
}

export function splitConstructor() {
  const rx = /a/;
  // SpeciesConstructor must reject a primitive before @@species lookup.
  Reflect.set(rx, "constructor", "invalid");
  try {
    "a".split(rx);
    return false;
  } catch (e) {
    return e instanceof TypeError;
  }
}

export function splitOverride() {
  const rx = /a/;
  const saved = ["", ""];
  Reflect.set(rx, Symbol.split, function (this: RegExp, input: string, n: number) {
    return this === rx && input === "a" && n === 2 ? saved : [];
  });
  return "a".split(rx, 2) === saved;
}

export function matchAllCheck() {
  const rx = /a/;
  const trace: string[] = [];
  Object.defineProperty(rx, Symbol.matchAll, {
    get() {
      trace.push("method");
      return () => null;
    },
  });
  try {
    "a".matchAll(rx);
    return false;
  } catch (e) {
    return e instanceof TypeError && trace.length === 0;
  }
}

export function replaceCollectFirst() {
  const rx = /a/g;
  const trace: number[] = [];
  const result = "aa".replace(rx, () => {
    trace.push(rx.lastIndex);
    rx.lastIndex = 9;
    return "a";
  });
  return result === "aa" && trace[0] === 0 && trace[1] === 9 &&
    trace.length === 2 && rx.lastIndex === 9;
}

export function conversionBeforeExec() {
  const rx = /a/;
  const trace: string[] = [];
  const value = {
    [Symbol.toPrimitive](hint: string) {
      trace.push(hint);
      Reflect.set(rx, "exec", () => null);
      return "a";
    },
  };
  return !rx.test(value as unknown as string) && trace.join(",") === "string";
}
