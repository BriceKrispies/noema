import { write } from "./bridge.js";

// A distinct entry in the same program. It has a real effect and a generator
// expression whose initialization Noema must refuse, even for a constant entry.
write(700);
export const unsupported = function* () {
  yield write(800);
};

export function mustRefuse(): number {
  return 1;
}
