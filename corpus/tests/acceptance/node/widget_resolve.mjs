// Calls resolveWidgetName from the compiled frontend module web/dist/widgets/load.js.
// usage: node widget_resolve.mjs
// stdin:  {"module": "<absolute path to load.js>", "names": [...], "available": [...], "defaultName": "..."}
//         names may contain null (a tool with no widget); available is the list of widget module names.
// stdout: {"results": [...]}, one per name in order; an undefined result is written as null.
import { pathToFileURL } from "node:url";
import { readStdinJson, writeStdoutJson } from "./io.mjs";

const input = await readStdinJson();
const mod = await import(pathToFileURL(input.module).href);
if (typeof mod.resolveWidgetName !== "function") {
  throw new Error(`load.js exports no resolveWidgetName; exports: ${Object.keys(mod).join(", ")}`);
}
const results = input.names.map((name) => {
  const r = mod.resolveWidgetName(name, input.available, input.defaultName);
  return r === undefined ? null : r;
});
writeStdoutJson({ results });
