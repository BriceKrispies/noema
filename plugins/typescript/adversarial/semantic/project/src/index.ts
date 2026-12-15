import { invoice, net } from "./invoice.js";
import { usageFee as estimate } from "./plan.js";

export function forecast(units: number): number {
  return estimate(units + 1);
}

export function probe(units: number): number {
  const line = invoice(units);
  const credit = 2;
  return line.base + net(line.usage.billed, credit) + forecast(units);
}
