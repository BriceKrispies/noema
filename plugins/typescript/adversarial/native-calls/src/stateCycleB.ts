import {run} from "./stateCycleA.js";
let seen = 0;
function mark() { seen++; return 2; }
function probe() {
  try { return run(mark()); }
  catch { return 10 + seen; }
}
export const result = probe();
export function fromB() { return result; }
