// A class that extends a host class (WG-6643): `super()` is the host's construction, the instance holds the host's handle,
// a field is the program's own, a member the declarations give to the host is written on the handle, and the host invokes
// the lifecycle callback.
export class Counter extends HTMLElement {
  count = 0;

  constructor() {
    super();
  }

  connectedCallback(): void {
    this.count += 1;
    this.title = "count " + this.count;
  }
}

// the host constructs the element and calls its lifecycle callback
export function register(name: string): number {
  customElements.define(name, Counter);
  return 1;
}

// the program constructs it and calls the callback itself
export function makeAndConnect(): number {
  const c = new Counter();
  c.connectedCallback();
  c.connectedCallback();
  return c.count;
}
