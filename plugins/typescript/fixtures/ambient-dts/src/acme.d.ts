// An ambient module declaration (WG-6978): declarations only, verified structurally by the census
// (`TypeScriptPlugin.JsAmbient`). Every node here is accounted as a host-boundary declaration entry; the uses in
// `use.ts` are host requests on the handles `acme.Widget` and `acme.make`.

declare module "acme" {
  export class Widget {
    constructor(n: number);
    label(): string;
    readonly size: number;
  }
  export function make(n: number): Widget;
  export const version: string;
}
