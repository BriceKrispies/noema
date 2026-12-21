class Parent {
  static amount = 42;
  static get answer(): number { return this.amount; }
  get answer(): number { return 3; }
}

export function inheritedStatics(): number {
  class Child extends Parent {}
  return Child.amount + Child.answer + new Child().answer;
}

export function ownFields(): number {
  class Item {
    static enabled = true;
    field = false;
    sentinel = null;
    other!: number;
  }
  const c = new Item();
  if (!Item.enabled || c.field !== false || c.sentinel !== null) return -1;
  return Object.keys(c).length;
}

export function constructorOrder(): number {
  let order = "";
  function tick(next: string): number { order += next; return 7; }
  class Item {
    seen = this.read();
    start = tick("F");
    constructor(public n = tick("P")) {}
    read(): number { return this.n ?? 0; }
  }
  const item = new Item();
  return order === "FP" ? 10 * item.seen + item.n : -1;
}
