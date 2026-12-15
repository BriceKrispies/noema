import { measure as read } from "./library.js";

export function histogram(measureCallback: (value: number) => number) {
  return ["🛠", read(1), measureCallback(2)];
}

export function left() {
  function repeated() { return 3; }
  return repeated();
}

export function right() {
  function repeated() { return 7; }
  return repeated();
}
