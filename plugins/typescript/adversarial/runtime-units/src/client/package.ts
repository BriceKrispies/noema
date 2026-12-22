import {advance} from "fixture-runtime-self";
import {value} from "#counter";
import {other} from "../decoy/local.js";

export function packageValue(): number {
  advance();
  return value + other();
}
