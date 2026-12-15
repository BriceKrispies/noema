import { weekendDays as readSetting } from "../settings.js";
import { configuredDays } from "./settings-api.js";
import { weekendDaysForRegion } from "./regional.js";

export function dashboardColumns(setting: string, region: string): ReadonlySet<number>[] {
  return [readSetting(setting), weekendDaysForRegion(region)];
}

export function auditColumns(setting: string): ReadonlySet<number> {
  return configuredDays(setting);
}
