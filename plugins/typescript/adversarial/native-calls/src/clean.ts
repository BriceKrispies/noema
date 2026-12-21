import { current as live, write, addFrom } from "./bridge.js";
import * as view from "./bridge.js";

write(7);

export function liveRead(): number {
  const later = () => view.current;
  const before = live;
  write(12);
  const result = 100 * before + later();
  write(before);
  return result;
}

export function reentrant(): number {
  const before = live;
  const result = addFrom(() => {
    write(20);
    return live;
  });
  write(before);
  return result;
}

export function enumRead(): number {
  return view.Status.Ready;
}
