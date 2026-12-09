// A class that extends a host class: its instances are made by the host's constructor (WG-6643).
export class Counter extends HTMLElement {
  count = 0;
  constructor() {
    super();
  }
  connectedCallback(): void {
    this.count += 1;
  }
}

export function makeCounter(): number {
  const c = new Counter();
  c.connectedCallback();
  return c.count;
}
