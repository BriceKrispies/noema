import type { Category } from "./model";

export const defaultLimit = 31;
export const recording = { edition: "winter", unit: "cents" } as const;

export function baseRate(category: Category): number {
  return category === "workbench" ? 7 : 11;
}

export function cap(amount: number, limit: number): number {
  return Math.min(amount, limit);
}

export function formatCents(amount: number): string {
  return `${amount}c`;
}
