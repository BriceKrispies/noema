export function orderedNumericArguments() {
  const log = {s: ""};
  const x = {[Symbol.toPrimitive](hint: string) { log.s += hint; return NaN; }};
  const y = {[Symbol.toPrimitive]() { log.s += "y"; return 1; }};
  const a = Math.max(x as unknown as number, (log.s += "a", y as unknown as number));
  return a !== a && log.s === "anumbery";
}

export function readBeforeArguments() {
  const saved = Math.min;
  try {
    const first = Math.min(4, (Reflect.set(Math, "min", () => 9), 3));
    return first === 3 && Math.min(4, 3) === 9;
  } finally { Reflect.set(Math, "min", saved); }
}

export function numericAbrupt() {
  const log = {s: ""};
  const token = {};
  const x = {[Symbol.toPrimitive]() { log.s += "x"; throw token; }};
  const y = {[Symbol.toPrimitive]() { log.s += "y"; return 1; }};
  try { Math.min(...[x, y] as unknown as number[]); return false; }
  catch (e) { return log.s === "x" && e === token; }
}

export function signedZero() {
  return 1 / Math.max(-0, 0) > 0 && 1 / Math.min(0, -0) < 0;
}
