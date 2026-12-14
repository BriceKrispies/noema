// @ts-nocheck
// Negative fixture (WG-6978): a declaration file holding runtime syntax. The structural check
// (`TypeScriptPlugin.JsAmbient.declarationsOnly`) fails for this file, so its nodes keep the ordinary
// layer-3 verdicts: the initializer and the call statement below refuse by name in the census instead of
// being accounted as host-boundary declaration entries.

declare function measure(): number;

export const boom: number = measure();

measure();
