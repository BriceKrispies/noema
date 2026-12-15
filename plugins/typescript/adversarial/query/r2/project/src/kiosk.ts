import type * as Domain from "./model";
import { total as evaluate } from "./summary";

export const calibrations = ["small", "large"] as const;
export type Calibration = Domain.Contents<typeof calibrations>;

export function preview(batch: readonly Domain.Packet[], large: boolean): number {
  return evaluate(batch, large ? 3 : 2);
}
