import { peek, poke, peekConst } from "./t1late.js";

export const early = 41;
export const seen: string[] = [];

const first = peek();
seen.push(first);
const second = poke(7);
seen.push(second);
const third = peekConst();
seen.push(third);
