// A RegExp iterator captures a new matcher and a starting cursor. Mutating
// the original cursor and shadowing its own exec must have no effect.
export function copiedCursor() {
  const rx = /a/g;
  rx.lastIndex = 1;
  Reflect.set(rx, "exec", () => null);
  const it = "aba".matchAll(rx);
  rx.lastIndex = 9;
  const first = it.next();
  const last = it.next();
  return !first.done && first.value.index === 2 && first.value[0] === "a" &&
    !!last.done && last.value === undefined && rx.lastIndex === 9;
}

// Without u or v, an empty match advances by one UTF-16 code unit.
export function emptyAdvance() {
  const it = "\uD83D\uDE00".matchAll(/(?:)/g);
  const a = it.next();
  const b = it.next();
  const c = it.next();
  return !a.done && !b.done && !c.done && a.value.index === 0 &&
    b.value.index === 1 && c.value.index === 2 && !!it.next().done;
}

export function directOnce() {
  // Only the string entry point requires the global flag.
  const rx = /a/;
  rx.lastIndex = 2;
  const it = rx[Symbol.matchAll]("aba");
  const hit = it.next();
  return !hit.done && hit.value.index === 0 && !!it.next().done && rx.lastIndex === 2;
}

export function stickyCursor() {
  const rx = /a/gy;
  rx.lastIndex = 1;
  const it = "aba".matchAll(rx);
  const one = it.next();
  const two = it.next();
  return !!one.done && !!two.done && one !== two && rx.lastIndex === 1;
}

// The string entry point and the protocol must not share a cached flags
// value. A separate read decides the clone's flags and iteration mode.
export function liveFlags() {
  const rx = /a/g;
  rx.lastIndex = 2;
  const state = { reads: 0 };
  Object.defineProperty(rx, "flags", {
    get() { state.reads++; return state.reads === 1 ? "g" : ""; },
  });
  const it = "aba".matchAll(rx);
  const first = it.next();
  return !first.done && first.value.index === 0 && !!it.next().done &&
    state.reads === 2 && rx.lastIndex === 2;
}

// The first next must see this override. A completed iterator must not
// read exec again, even when the original matcher would now succeed.
export function deferredExec() {
  const rx = /a/g;
  const it = "a".matchAll(rx);
  const old = RegExp.prototype.exec;
  const state = { calls: 0 };
  try {
    Reflect.set(RegExp.prototype, "exec", function (this: RegExp, text: string) {
      if (this !== rx && text === "a") state.calls++;
      return null;
    });
    const first = it.next();
    Reflect.set(RegExp.prototype, "exec", old);
    const second = it.next();
    return !!first.done && !!second.done && first !== second && state.calls === 1;
  } finally {
    Reflect.set(RegExp.prototype, "exec", old);
  }
}

// The exception escapes unchanged. It does not close the iterator or
// undo the write to the clone's cursor.
export function retryAfterThrow() {
  const rx = /a/g;
  const it = "aba".matchAll(rx);
  const old = RegExp.prototype.exec;
  const marker = {};
  try {
    Reflect.set(RegExp.prototype, "exec", function (this: RegExp) {
      this.lastIndex = 1;
      throw marker;
    });
    it.next();
    return false;
  } catch (e) {
    if (e !== marker) return false;
  } finally {
    Reflect.set(RegExp.prototype, "exec", old);
  }
  const hit = it.next();
  return !hit.done && hit.value.index === 2 && rx.lastIndex === 0;
}

// Get(result, "0") happens once before an empty-match advance. The
// result returned to the client is the actual object supplied by exec.
export function observableResult() {
  const it = "abc".matchAll(/./g);
  const old = RegExp.prototype.exec;
  const state = { trace: "" };
  const result = { get 0() { state.trace += "r"; return ""; } };
  try {
    Reflect.set(RegExp.prototype, "exec", function (this: RegExp) {
      state.trace += this.lastIndex === 0 ? "a" : "b";
      return this.lastIndex === 0 ? result : null;
    });
    const first = it.next();
    const second = it.next();
    return !first.done && (first.value as unknown) === result &&
      !!second.done && state.trace === "arb";
  } finally {
    Reflect.set(RegExp.prototype, "exec", old);
  }
}

export function receiverBrand() {
  const it = "a".matchAll(/a/g);
  const next = it.next;
  try {
    next.call({});
    return false;
  } catch (e) {
    return e instanceof TypeError && !it.next().done;
  }
}
