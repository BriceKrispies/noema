// Global augmentations used by the classic legacy script and by the pages.
import type { FeatureFlags } from "./settings.js";

export interface QuarryBoot {
  page: string;
  appTitle: string;
}

declare global {
  interface Window {
    QUARRY_BOOT?: QuarryBoot;
    fflate?: typeof import("fflate");
    legacyDispatch?: (el: Element) => void;
    __quarryFlags?: FeatureFlags;
  }
}

export {};
