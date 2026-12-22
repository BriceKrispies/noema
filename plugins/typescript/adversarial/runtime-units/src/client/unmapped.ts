import "../provider/earlier.js";
import {count} from "fixture-runtime-no-loader";

export function unmapped(): number {
  return count;
}
