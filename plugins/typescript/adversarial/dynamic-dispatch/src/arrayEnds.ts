export function borrowedPop() {
  const o = {0: 7, length: 1};
  const x = Reflect.apply(Array.prototype.pop, o, []);
  return x === 7 && o.length === 0 && !(0 in o);
}
export function borrowedShift() {
  const o = {0: 7, 2: 8, length: 3} as any;
  const x = Reflect.apply(Array.prototype.shift, o, []);
  return x === 7 && o.length === 2 && !(0 in o) && o[1] === 8 && !(2 in o);
}
export function borrowedUnshift() {
  const o = {1: 8, length: 2} as any;
  const x = Reflect.apply(Array.prototype.unshift, o, [7]);
  return x === 3 && o[0] === 7 && o.length === 3 && !(1 in o) && o[2] === 8;
}
export function throwingPop() {
  const token = {};
  const o = {get 0() { throw token; }, length: 1};
  try { Reflect.apply(Array.prototype.pop, o, []); }
  catch (e) { return e === token && o.length === 1 && 0 in o; }
  return false;
}
export function partialPop() {
  const o = {0: 7, length: 1};
  Object.defineProperty(o, "length", {writable: false});
  try { Reflect.apply(Array.prototype.pop, o, []); }
  catch (e) { return e instanceof TypeError && o.length === 1 && !(0 in o); }
  return false;
}
export function orderedPop() {
  const log = {s: ""};
  const o = {
    get length() { log.s += "L"; return 1; },
    set length(v: number) { log.s += v; },
    get 0() { log.s += "G"; return 9; }
  };
  const x = Reflect.apply(Array.prototype.pop, o, []);
  return x === 9 && log.s === "LG0" && !(0 in o);
}
