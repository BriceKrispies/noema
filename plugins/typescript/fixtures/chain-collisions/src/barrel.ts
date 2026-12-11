// Import resolution: re-exports, export *, namespace imports, type-only elision and a side-effect import.
export { f as triple } from "./impl.js";
export { default as bump } from "./impl.js";
export * from "./more.js";
export * as impl from "./impl.js";
export type { Shape } from "./impl.js";
