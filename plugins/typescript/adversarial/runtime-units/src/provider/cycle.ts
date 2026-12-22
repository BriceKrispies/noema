import {read} from "../client/cycle.js";

function capture(): number {
  try {
    return read();
  } catch {
    return 7;
  }
}

// The client entry reaches this statement before initializing start.
export const seen = capture();
