type Read = () => number;

export function siblingSavedIdentity() {
  let f: Read = (): number => f === saved ? 11 : 12;
  const saved: Read = f;
  const before = saved();
  f = () => 13;
  return before === 11 && saved() === 12 && f() === 13;
}

export function siblingBeforeAfter() {
  const log = {s: ""};
  const read = (): number => { log.s += "r"; return later; };
  try { read(); }
  catch (e) { log.s += e instanceof ReferenceError ? "t" : "!"; }
  const later = (log.s += "d", 9);
  return read() === 9 && log.s === "rtdr";
}

export function siblingLetWithoutInitializer() {
  const read = (): string => typeof later;
  let caught = false;
  try { read(); }
  catch (e) { caught = e instanceof ReferenceError; }
  let later: number | undefined;
  const initial = read();
  later = 7;
  return caught && initial === "undefined" && read() === "number";
}

export function siblingInitializerOrder() {
  const log = {s: ""};
  const left = (): number => right, middle = (log.s += "m", 3), right = (log.s += "r", middle + 1);
  return left() === 4 && log.s === "mr";
}

export function siblingNestedGetter() {
  const obj = {get read(): Read { return () => later; }};
  const saved = obj.read;
  let later = 4;
  const first = saved();
  later = 9;
  return first === 4 && saved() === 9;
}

export function siblingAbruptBeforeDeclaration() {
  const holder = {read: (): number => 0};
  const token = {};
  const stop = (): number => { throw token; };
  try {
    holder.read = () => later;
    const first = stop();
    const later = first + 1;
    return false;
  } catch (e) {
    if (e !== token) return false;
  }
  try { holder.read(); }
  catch (e) { return e instanceof ReferenceError; }
  return false;
}

export function siblingShadowedBinding() {
  const x = 5;
  const outer = () => x;
  let saved: Read = outer;
  {
    const inner = (): number => x;
    saved = inner;
    const x = 17;
  }
  return saved() === 17 && outer() === 5;
}

export function siblingLoopBodies() {
  let a: Read = () => -1;
  let b: Read = () => -1;
  for (let i = 0; i < 2; i++) {
    const read = (): number => item;
    const item = i;
    if (i === 0) a = read;
    else b = read;
  }
  return a() === 0 && b() === 1;
}

export function siblingLoopHeader() {
  let i = 0;
  for (let read: Read = () => value, value = 7; i < 1; i++) {
    value = 8;
    if (read() !== 7) return false;
  }
  return i === 1;
}

export function siblingHoistedRead() {
  const saved = read;
  let before = false;
  try { saved(); }
  catch (e) { before = e instanceof ReferenceError; }
  const later = 7;
  function read(): number { return later; }
  return before && saved() === 7 && saved === read;
}
