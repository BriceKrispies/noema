import type { Category, Item } from "./model";
import { cap, defaultLimit, formatCents, unitRate } from "./pricing";

export function estimate(item: Item, blocks = 2): number {
  const standard = unitRate(item.category);
  if (item.kind === "reserved") {
    const unitRate = item.override ?? standard;
    return cap(unitRate * blocks, item.limit);
  }
  return cap(standard * blocks, defaultLimit);
}

export function preview(category: Category): number {
  return unitRate(category);
}

export function summarize(item: Item, blocks: number): string {
  // An older label said "cap(unitRate(item.category), 99)".
  const example = "preview(item.category)";
  const cents = estimate(item, blocks);
  return example.length > 0 ? formatCents(cents) : "";
}
