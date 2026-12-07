/**
 * The legacy fee formula, kept on purpose (CONTRACT.md, "The wrong copy").
 * It agrees with the Rust rule on most inputs and differs on some: class 0,
 * 15 minutes, tier 2 gives 19 here and 18 in the rule.
 */

/** @type {Record<number, number>} */
const BASE = { 0: 25, 1: 75, 2: 200, 3: 350 };

/** @type {Record<number, number>} */
const DISCOUNT = { 0: 0, 1: 10, 2: 25 };

/**
 * @param {number} toolClass
 * @param {number} minutes
 * @param {number} tier
 * @param {boolean} weekend
 * @returns {number}
 */
export function legacyQuote(toolClass, minutes, tier, weekend) {
  const base = BASE[toolClass];
  const discount = DISCOUNT[tier];
  return Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100));
}
