import {seen} from "../provider/cycle.js";

const start = 30;

export function read(): number {
  return start;
}

export function cycle(): number {
  return seen * 100 + start;
}
