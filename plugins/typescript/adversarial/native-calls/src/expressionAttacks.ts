// Each function is a no-argument compiler oracle. Explicit named refusal
// is preferable to a wrong value if the operation is not modeled.
export function discardedArrayBinding() {
  let x = 1;
  true && ([x] = [7]);
  return x; // 7
}

export function discardedNamedBinding() {
  let x = 1;
  true && ({n: x} = {n: 8});
  return x; // 8
}

export function boxedCastWrite() {
  let x = 1;
  const read = () => x;
  true && ((x as number) = 9);
  return read(); // 9
}

export function boxedArrayWrite() {
  let x = 1;
  const read = () => x;
  true && ([x] = [6]);
  return read(); // 6
}

function* replacementRow() { yield 9; }
function* replacementRows() { yield [8]; }

export function ownRowIterator() {
  const row = [1];
  Reflect.set(row, Symbol.iterator, replacementRow);
  for (const [x] of [row]) return x;
  return -1; // 9 from the loop, or refuse an overridden array iterator
}

export function ownOuterIterator() {
  const rows = [[1]];
  Reflect.set(rows, Symbol.iterator, replacementRows);
  for (const [x] of rows) return x;
  return -1; // 8 from the loop, or refuse an overridden array iterator
}

export function skipElidedGetter() {
  let reads = 0;
  const row: any = {
    [Symbol.iterator]() {
      return {next() { return {done: false, get value() { reads++; return 4; }}; }};
    }
  };
  for (const [, x] of [row]) return x * 10 + reads;
  return -1; // 41, only the second value is read
}

export function skipDoneGetter() {
  let reads = 0;
  const row: any = {
    [Symbol.iterator]() {
      return {next() { return {done: true, get value() { reads++; return 4; }}; }};
    }
  };
  for (const [x] of [row]) return x === undefined ? reads : -2;
  return -1; // 0, a completed step has no value read
}

export function capturedNextMethod() {
  let n = 0;
  const row: any = {
    [Symbol.iterator]() {
      return {
        next() {
          this.next = () => ({done: false, value: 8});
          return {done: false, value: ++n};
        }
      };
    }
  };
  for (const [a, b] of [row]) return a * 10 + b;
  return -1; // 12, next is acquired once
}

export function pushAfterMethodSwap() {
  const xs = [1];
  const length = xs.push(Reflect.set(xs, "push", () => 88) ? 7 : 8);
  return length * 100 + xs[1]; // 207, already acquired original method
}

export function pushReadOnlyLength() {
  const xs = [1];
  Object.freeze(xs);
  try { xs.push(); return false; } catch { return true; } // true
}

export function capturedPairs() {
  const values: Array<() => number> = [];
  for (const [a, b] of [[1, 2], [3, 4]]) values.push(() => a * 10 + b);
  return values[0]() * 100 + values[1](); // 1234
}

export function stackVisible() { return typeof Error('x').stack === 'string'; }

function make(seed: number) {
  const saved = read;
  var seed = 9;
  function read() { return seed; }
  return saved();
}
export function captureRedeclaredParam() { return make(1); }
export function captureClosureVar() {
  const run = () => {
    const saved = read;
    if (saved() !== undefined) return -1;
    var slot = 1;
    function read() { return slot; }
    var slot = 9;
    return saved();
  };
  return run();
}

export function appendAfterResize() {
  const xs = [5, 6, 7];
  const alias = xs;
  const n = xs.push((alias.length = 1), 8);
  return n === 3 && xs[0] === 5 && xs[1] === 1 && xs[2] === 8;
}
export function appendWithHoles() {
  const xs = [0];
  xs.length = 4;
  const n = xs.push(7, 8);
  return n === 6 && !(2 in xs) && xs[4] === 7 && xs[5] === 8;
}
export function appendFrozenArgument() {
  const xs = [0];
  const stop = () => { Object.freeze(xs); return 3; };
  return xs.push(stop());
}

export function deletedPush() {
  const a: number[] = [];
  const p = Reflect.getPrototypeOf(a)!;
  Reflect.deleteProperty(p, "push");
  try { return a.push(7); } catch { return 9; }
}

export function decimalBoundaries() {
  return String(-0) === "0" && String(1000) === "1000" &&
    String(9007199254740991) === "9007199254740991" &&
    String(-9007199254740991) === "-9007199254740991" &&
    String(9007199254740992) === "9007199254740992" &&
    String(0.125) === "0.125" && String(1e21) === "1e+21";
}
