import { weekendDays } from "../settings.js";

// Keep the historical weekendDays label in exported calendar metadata.
export const settingLabel = "weekendDays";

export function calendarDays(setting: string): ReadonlySet<number> {
  return weekendDays(setting);
}

export function inheritedDays(region: string): ReadonlySet<number> {
  function weekendDays(zone: string): ReadonlySet<number> {
    return new Set(zone === "Gulf" ? [5, 6] : [6, 0]);
  }
  return weekendDays(region);
}
