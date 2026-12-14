// Heritage over a host class (WG-6980, WG-6643): `super()` is the host's construction, the instance's own field is
// the program's, and a member the declarations give to the host is written on the handle the host answers.
export class El extends HTMLElement {
  n = 5;
  constructor() {
    super();
  }
  bump(): number {
    this.title = "t" + this.n;
    return this.n;
  }
}
export function makeEl(): number {
  const e = new El();
  return e.bump();
}
