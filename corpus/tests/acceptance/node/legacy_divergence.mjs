// The legacy JavaScript fee formula from CONTRACT.md ("The wrong copy"), evaluated with JS float semantics.
// usage: node legacy_divergence.mjs
// stdin:  {"points": [[class, minutes, tier, flags], ...]}
// stdout: {"values": [...]}; a NaN result (an input the formula has no base or discount for) is written as "NaN".
// The formula as written has no waived bit: flags contributes only its weekend bit (bit 0).
import { readStdinJson, writeStdoutJson } from "./io.mjs";

const BASE = [25, 75, 200, 350];   // base cents per started 15 minutes, by class
const DISCOUNT = [0, 10, 25];      // discount percent, by tier

function legacy(cls, minutes, tier, flags) {
  const base = BASE[cls];
  const discount = DISCOUNT[tier];
  const weekend = (flags & 1) === 1;
  return Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100));
}

const input = await readStdinJson();
const values = input.points.map(([c, m, t, f]) => {
  const v = legacy(c, m, t, f);
  return Number.isNaN(v) ? "NaN" : v;
});
writeStdoutJson({ values });
