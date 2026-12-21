// Module instantiation creates the object even if the declaration body needs
// a construct the native interpreter cannot yet run.
function unsupported(n: number) {
  switch (n) {
    case 0:
      const tag = 4;
      return tag;
    default:
      return 5;
  }
}
function different(n: number) { return n; }

export function observedKind() {
  return typeof unsupported === "function";
}
export function observedIdentity() {
  return unsupported === (unsupported as typeof unsupported) && unsupported !== different;
}
export function refusedFunctionEscape() {
  return unsupported;
}
export function refusedFunctionInvoke() {
  const invoke = (unsupported as typeof unsupported);
  return invoke(0);
}

// Every call allocates one binding prior to user code. The declaration does
// not replace it, and separate activations cannot share the object or capture.
function earlier(seed: number) {
  const before = read;
  function read() { return seed; }
  return before === read && before() === seed;
}
function makeReader(seed: number) {
  return read;
  function read() { return seed; }
}
export function earlyIdentity() {
  const a = makeReader(2);
  const b = makeReader(7);
  return earlier(3) && a !== b && a() === 2 && b() === 7 && a() === 2;
}

export function nestedEarlyReference() {
  const factory = (seed: number) => {
    const get = () => read;
    function read() { return seed; }
    return get;
  };
  const a = factory(3);
  const b = factory(5);
  return a() === a() && a() !== b() && a()() === 3 && b()() === 5;
}

export function earlyReceiver() {
  const pair = {value: 7, read};
  function read(this: {value: number}) { return this.value; }
  return pair.read() === 7 && pair.read === read;
}

export function earlyLexicalCapture() {
  const value = 17;
  const before = read;
  function read() { return value; }
  return before();
}

export function refusedLocalEscape() {
  return inner;
  function inner(n: number) {
    switch (n) {
      case 1:
        const tag = 5;
        return tag;
      default:
        return 6;
    }
  }
}
