export function includesLive() {
  const xs = [1];
  const log = {s: ""};
  Object.defineProperty(xs, "includes", {get() {
    log.s += "g";
    return function(this: number[], n: number) {
      log.s += this === xs ? "r" : "!";
      return n === 2;
    };
  }});
  return xs.includes((log.s += "a", 2)) && log.s === "gar";
}

export function includesEarlyStop() {
  const xs = [1, 2, 3];
  const log = {s: ""};
  Object.defineProperty(xs, "2", {get() { log.s += "x"; throw 1; }});
  return xs.includes(2, -2) && log.s === "";
}

export function includesConversion() {
  const xs: number[] = [];
  const log = {s: ""};
  const from = {[Symbol.toPrimitive](hint: string) { log.s += hint; xs[1] = 5; return 0; }};
  if (xs.includes(5, from as unknown as number)) return false;
  xs[0] = 3;
  const result = xs.includes(5, from as unknown as number);
  return !result && xs[1] === 5 && log.s === "number";
}
