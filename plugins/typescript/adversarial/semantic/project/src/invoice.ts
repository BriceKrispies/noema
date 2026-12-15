import { breakdown } from "./plan.js";
import { overage } from "./tariff.js";

export function invoice(units: number) {
  const draft = breakdown({ billed: overage(units), units });
  return draft;
}

export function net(overage: number, credit: number): number {
  return overage > credit ? overage - credit : 0;
}
