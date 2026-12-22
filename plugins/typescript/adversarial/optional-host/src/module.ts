let state = 1;
function make() {
  state += 1;
  let captured = 0;
  return (n: number) => {
    captured += n;
    state = state * 10 + n;
    if (n === 0) throw state;
    return captured;
  };
}

// A reply can invoke the same closure more than once during module startup.
globalThis.probe?.(make());
export function readState() { return state; }
