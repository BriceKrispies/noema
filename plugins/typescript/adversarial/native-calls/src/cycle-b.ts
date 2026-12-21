import * as state from "./cycle-a.js";
import { bump, amount } from "./cycle-a.js";

function inspect(): number {
  let result = 0;
  try { result += state.amount; } catch { result += 1; }
  try { result += bump(); } catch { result += 2; }
  return result;
}

export const early = inspect();

export function reverseRead(): number {
  return 100 * early + amount;
}

import { readFixed } from "./cycle-a.js";
function inspectFixed(): number {
  try { return readFixed(); } catch { return -1; }
}
export const beforeFixed = inspectFixed();
export function literalReverse(): number { return beforeFixed; }
