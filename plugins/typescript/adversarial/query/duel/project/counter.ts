import { measure as tick, seal as stamp, Dial, Gauge } from "./ledger";
import type { NumericColumns } from "./ledger";

export function nest(tick: (n: number) => number, amount: number): number {
  return tick(amount) + 1;
}

export function calibrate(amount: number): number {
  return tick(amount) - 1;
}

export function sweep(amount: number): number {
  return nest(tick, amount);
}

export function finish(amount: number): number {
  return tick(sweep(amount));
}

export function shiftOnce(gauge: Gauge, amount: number): number {
  return gauge.shift(amount);
}

export function dialReading(amount: number): number {
  return shiftOnce(new Dial(), amount);
}

export const countSample = stamp(6);
export const tagSample = stamp("6");
export const columns: NumericColumns = { wet: 4, dry: 9 };
const drawer = ["north", 11, false] as const;
export const drawerSlot = drawer[1];

export function routeWest(amount: number): number {
  const relay = calibrate;
  return relay(amount) + sweep(amount);
}

export function routeEast(amount: number): number {
  const swivel = calibrate;
  return swivel(amount) + sweep(amount);
}
