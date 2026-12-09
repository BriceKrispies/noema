// A re-export chain: a named and aliased re-export, a star re-export and a namespace re-export.
export { f as triple } from "./impl.js";
export { default as bump } from "./impl.js";
export * from "./more.js";
export * as impl from "./impl.js";
