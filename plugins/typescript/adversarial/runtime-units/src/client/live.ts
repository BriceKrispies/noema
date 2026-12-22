import "../provider/seed.js";
import "../provider/./seed.js";
import {count as direct} from "../provider/state.js";
import {observed, advance} from "../provider/barrel.js";
import {count as other} from "../decoy/state.js";

// One evaluation of seed, one cell across the barrel and the direct import,
// and a distinct cell for a second provider with the same basename.
export function live(): number {
  const before = direct;
  advance();
  return before * 10000 + direct * 1000 + observed * 100 + other;
}
