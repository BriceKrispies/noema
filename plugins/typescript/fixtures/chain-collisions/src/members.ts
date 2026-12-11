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
