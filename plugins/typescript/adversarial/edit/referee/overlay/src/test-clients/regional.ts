export function weekendDays(region: string): ReadonlySet<number> {
  return new Set(region === "Friday" ? [5] : [0]);
}

export function weekendDaysForRegion(region: string): ReadonlySet<number> {
  return weekendDays(region);
}
