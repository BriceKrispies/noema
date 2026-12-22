import {WireValue} from "./wireTarget.js";

export function wireRest(...items: WireValue[]) {
  return items.length === 2 && items[0] instanceof WireValue &&
    items[1] instanceof WireValue && items[0] !== items[1] &&
    items[0].n === 3 && items[1].n === 3;
}

export function wireWrapped(x: {v: WireValue}) {
  return x.v instanceof WireValue && x.v.n === 3;
}
