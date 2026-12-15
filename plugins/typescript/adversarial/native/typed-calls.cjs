"use strict";
// No project code executes. Challenge the virtual call checker under both
// strict and permissive TypeScript configurations with the pinned compiler.
const assert = require("node:assert/strict");
const path = require("node:path");
const {toolchain,project} = require("../../project/compiler.cjs");
const {eligible} = require("../../project/native-typed.cjs");
const tools = toolchain(process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib"));
for (const strict of [true,false]) {
  const model = project(tools,new Map([
    ["tsconfig.json", JSON.stringify({compilerOptions:{strict,target:"ES2022",module:"ES2022",
      outDir:"dist",skipLibCheck:true,types:[]}})],
    ["a.ts", [
      "export const x = 1;",
      "export function method(this: {x:number}, b:boolean) { return b ? 1 : 0; }",
      "export const arrow: (b:boolean)=>number = b => b ? 1 : 0;",
      "type P = null extends string ? boolean : number;",
      "export function conditional(x:P) { return x ? 1 : 0; }",
      "export function count(x:number) { return x; }",
      "export function pair(v: {name:string, flags:[boolean,number]}) { return v.name; }"
    ].join("\n")]
  ]));
  const num = "num:3ff0000000000000";
  const pair = "rec:{006e0061006d0065=str:0078,0066006c006100670073=arr:[bool:1,"+num+"]}";
  const rows = [
    ["receiver","method","bool:1"], ["annotation","arrow","bool:0"],
    ["needs-strict","conditional",num], ["needs-loose","conditional","bool:1"],
    ["noncanonical","count","num:7ff8000000000000"], ["canonical","count","num:nan"],
    ["tuple","pair",pair], ["wrong-field","pair",pair.replace("bool:1","str:0078")],
    ["short-tuple","pair",pair.replace(","+num,"")]
  ].map(([id,name,arg])=>({id,key:"a.ts:"+name,args:[arg]}));
  assert.deepEqual(eligible(tools.ts,model,rows),
    strict ? ["annotation","needs-strict","canonical","tuple"] : ["annotation","canonical","tuple"]);
}
console.log("Receiver, annotation, nullability, NaN, record and tuple checks passed.");
