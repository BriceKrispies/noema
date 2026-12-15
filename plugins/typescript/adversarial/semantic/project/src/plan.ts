export { overage as usageFee } from "./tariff.js";

export type Breakdown<T> = {
  base: number;
  usage: T;
};

export function breakdown<T>(usage: T): Breakdown<T> {
  return { base: 7, usage };
}
