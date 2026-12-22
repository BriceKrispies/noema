import {Marker} from "../provider/absent.mjs";
export type {Marker as PublicMarker} from "../provider/absent.mjs";

// A syntactically ordinary import erased by the checker has no runtime dependency.
export function erased(): Marker {
  return 4;
}
