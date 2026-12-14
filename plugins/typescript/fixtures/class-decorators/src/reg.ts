// Registration by a class decorator (WG-6980): the decorator application at class definition calls
// `customElements.define` on the host boundary with the class as a value, so the application is host-relative and the
// host's answers (including constructing the class) are recorded in the case.
function makeReg(tag: string): (v: any, ctx: any) => any {
  return (v: any, ctx: any) => {
    customElements.define(tag, v);
    return v;
  };
}
@makeReg("x-thing")
export class RegEl extends HTMLElement {
  connectedCallback(): void {
    this.title = "reg";
  }
}
export function regInfo(): number {
  return 1;
}
