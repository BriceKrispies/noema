// @ts-nocheck
// Negative shape (WG-6978 review): an import-equals module binding in a declaration file. The structural
// check fails for this file, so the declaration refuses by name (`import-equals`, and its module reference
// as `external-module`) instead of counting as a host-boundary declaration entry.
import r3 = require("./ok");
export declare const y3: typeof r3;
