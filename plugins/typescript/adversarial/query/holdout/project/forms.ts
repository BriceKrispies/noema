import { offset as nudge, pigment as dye } from "./press";
import type { Register } from "./press";

export function inspect(seed: number): number {
  const packet: Register = { leaf: seed, rim: 2, seam: 1 };
  return packet.leaf + packet.rim;
}

export function mix(): string {
  const firstSwatch = dye(false);
  const secondSwatch = dye(0);
  return firstSwatch + secondSwatch;
}

export function accent(seed: number): number {
  return nudge(seed) - 1;
}

export function crease(nudge: number, seed: number): number {
  return nudge - seed;
}

export function fold(seed: number): number {
  return crease(accent(seed), seed);
}

export function margin(seed: number): number {
  return seed < 0 ? seed * 3 + 1 : seed * 3 - 1;
}
