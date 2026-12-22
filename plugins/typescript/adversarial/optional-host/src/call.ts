let state = 1;
function make() {
  state += 1;
  return function listener(this: unknown, n: number) {
    // A callback supplied to the host is invoked as an ordinary function.
    state = this === undefined ? state * 10 + n : 99;
    return state;
  };
}

export function observe() {
  try {
    const reply = globalThis.probe?.(make());
    return reply === undefined ? state : state * 100 + reply;
  } catch (error) {
    if (error instanceof TypeError) {
      return error.message === "globalThis.probe is not a function" ? 500 + state : -500;
    }
    return -state;
  }
}

// The second read of bridge can yield a different object. The call must
// keep the first receiver and its getter result, even through parentheses.
export function changedReceiver() {
  const reply = (bridge.invoke)?.(make(), bridge.version);
  return reply === undefined ? state : state * 100 + reply;
}

// Losing the Reference for a direct ambient function must not give it
// the receiver used by a property call.
export function direct() {
  probe?.(make());
  return state;
}

// Unobservable source parentheses, comments and erased casts must not leak
// into the TypeError that fresh JavaScript reports for a non-callable member.
export function nonCallable() {
  try {
    ((bridge as typeof bridge) /* receiver */ .invoke)?.(make(), 42);
    return -1;
  } catch (error) {
    return error instanceof TypeError && error.message === "bridge.invoke is not a function" ? state : -2;
  }
}

export function optionalReceiver() {
  globalThis?.probe?.(make());
  return state;
}
