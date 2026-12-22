import {advance} from "fixture-runtime-map";
import {value} from "../provider/mapped";

export function mapped(): number {
  advance();
  return value;
}
