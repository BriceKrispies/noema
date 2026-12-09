// A re-export chain: a renamed re-export, a star re-export of ./consts-a.js and a namespace re-export of it.
export { TOTAL as SUM } from "./consts-b.js";
export * from "./consts-a.js";
export * as ns from "./consts-a.js";
