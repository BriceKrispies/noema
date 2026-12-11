// Class members whose names coincide across kinds (ECMA-262 ClassDefinitionEvaluation, DefineField).
export class Both {
  tag = "field";
  tag2(): string {
    return "method";
  }
  static tag = "static-field";
  get val(): number {
    return 1;
  }
  other = 5;
  static other(): number {
    return 9;
  }
}

export function fieldShadowsNothing(): string {
  return new Both().tag;
}

export function staticField(): string {
  return Both.tag;
}

export function staticMethodSameName(): number {
  return Both.other();
}

export function instanceFieldSameName(): number {
  return new Both().other;
}

export class Shadow {
  v = 10;
  get w(): number {
    return this.v + 1;
  }
  m(): number {
    return 1;
  }
}

export class Sub extends Shadow {
  // a field named like the base's method shadows it on the instance
  m = (): number => 2;
  get v2(): number {
    return this.v * 2;
  }
}

export function fieldOverMethod(): number {
  return new Sub().m();
}

export function accessorInherited(): number {
  return new Sub().w + new Sub().v2;
}

// Class members named like built-in methods, and a private name beside a public one of the same spelling.
export class Bag {
  #size = 3;
  size = 4;
  private items: number[] = [];
  push(x: number): number {
    this.items = [...this.items, x];
    return this.items.length;
  }
  includes(x: number): boolean {
    return this.items.length >= x;
  }
  map(k: number): number {
    return this.items.length * k;
  }
  getSize(): number {
    return this.#size * 10 + this.size;
  }
}

export function bagUse(): number {
  const b = new Bag();
  b.push(1);
  b.push(2);
  return b.push(3) + (b.includes(2) ? 100 : 0) + b.map(2) + b.getSize();
}

// built-in string methods on a receiver with effects
export function stringsOnEffects(s: string | undefined): number {
  const b = new Bag();
  const n = (s ?? "a,b,c").split(",").length;
  return n * 100 + b.push(n) + (s ?? "xy").indexOf("y");
}

export function bagPush(): number {
  const b = new Bag();
  return b.push(5);
}
export function bagSize(): number {
  return new Bag().getSize();
}
export function bagIncludes(): boolean {
  const b = new Bag();
  b.push(2);
  return b.includes(2);
}
export function bagMap(): number {
  return new Bag().map(2);
}
