export function selectedBeforeArgument() {
  const a = [7]
  const trace = {s: ""}
  Object.defineProperty(a, "splice", {
    configurable: true,
    get() {
      trace.s += "g"
      return function(this: unknown) {
        trace.s += this === a ? "c" : "!"
        return [7]
      }
    }
  })
  const removed = a.splice((trace.s += "a", 0), 1)
  return removed[0] === 7 && trace.s === "gac" && a.length === 1
}


export function spliceGrow() {
  const a = [0, 1, 2, 3];
  const lost = a.splice(-3, 1, 8, 9);
  return lost.length === 1 && lost[0] === 1 && a.length === 5 &&
    a[0] === 0 && a[1] === 8 && a[2] === 9 && a[3] === 2 && a[4] === 3;
}
export function spliceHoles() {
  const a = [0, 1, 2, 3];
  Reflect.deleteProperty(a, "1");
  const lost = a.splice(0, 3, 9);
  return lost.length === 3 && !(1 in lost) && lost[2] === 2 &&
    a.length === 2 && a[0] === 9 && a[1] === 3 && !(2 in a);
}
export function spliceOmitted() {
  const a = [0, 1, 2];
  const m = Array.prototype.splice;
  const x = Reflect.apply(m, a, []);
  const y = Reflect.apply(m, a, [1, undefined]);
  const z = Reflect.apply(m, a, [1]);
  return x.length === 0 && y.length === 0 && z.length === 2 && a.length === 1;
}
export function spliceOrder() {
  const a = [1, 2, 3];
  const log = {s: ""};
  const index = {valueOf() { log.s += "i"; return 1; }};
  const count = {valueOf() { log.s += "d"; return 1; }};
  Object.defineProperty(a, "constructor", {get() { log.s += "s"; return Array; }});
  const gone = a.splice(index as any, count as any);
  return log.s === "ids" && gone[0] === 2 && a[1] === 3;
}
export function spliceInterrupted() {
  const a = [0, 1, 2, 3];
  const token = {};
  Object.defineProperty(a, "2", {get() { throw token; }});
  try { a.splice(0, 1); }
  catch (e) { return e === token && a[0] === 1 && a.length === 4; }
  return false;
}
