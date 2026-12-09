// Classes: field initialisation order, parameter properties, private names, static methods, accessors with
// side effects, super calls and getters, overrides, instanceof across chains. No static fields or blocks,
// no decorators, no classes extending built-ins, no function values passed as arguments.

// Field initialisers run before the constructor body; the body's assignment to `hits` is the value that stays.
class Counter {
  hits = 0;
  step = 2;
  constructor(public base: number) {
    this.hits = base;
  }
  total(): number {
    return this.hits + this.step;
  }
}

/** Field initialisers, a body assignment over an initialised field, and a parameter property. */
export function fieldDefaultsThenCtor(n: number): number[] {
  const c = new Counter(n);
  return [c.hits, c.step, c.base, c.total()];
}

class Pair {
  constructor(
    public readonly first: number,
    public second: number,
  ) {}

  swapped(): Pair {
    return new Pair(this.second, this.first);
  }
}

/** Parameter properties: a mutable field changed after construction, and a swapped copy that does not touch the original. */
export function paramPropertyCopies(x: number): number[] {
  const p = new Pair(x, x * 2);
  p.second = p.second + 1;
  const q = p.swapped();
  return [p.first, p.second, q.first, q.second];
}

class Vault {
  #secret: number;

  constructor(secret: number) {
    this.#secret = secret;
  }

  /** Private names belong to the class: the method reads and writes `#secret` of the other instance too. */
  exchange(other: Vault): number {
    const mine = this.#secret;
    this.#secret = other.#secret;
    other.#secret = mine;
    return this.#secret;
  }
}

/** Two vaults swap their private values twice; the result is the first value seen by each vault. */
export function privateNameIsolation(a: number, b: number): number {
  const v = new Vault(a);
  const w = new Vault(b);
  const first = v.exchange(w);
  const second = v.exchange(w);
  return first * 1000000 + second;
}

class Affine {
  static scale(x: number): number {
    return x * 3 + 1;
  }

  static twice(x: number): number {
    return Affine.scale(Affine.scale(x));
  }

  static shifted(x: number, by: number): number {
    return Affine.twice(x) - by;
  }
}

/** Static methods calling each other through the class name, with an argument subtracted last. */
export function staticMethodChain(x: number): number {
  return Affine.shifted(x, 4);
}

class Ticket {
  private issued = 0;
  private log: number[] = [];

  /** A getter with a side effect: every read issues the next number and records it. */
  get next(): number {
    this.issued += 1;
    this.log.push(this.issued);
    return this.issued;
  }

  get history(): number[] {
    return this.log;
  }
}

/** Getter side effects: `n` reads in a loop, then one read whose value is combined with the recorded length. */
export function getterSideEffectOrder(n: number): number[] {
  const t = new Ticket();
  for (let i = 0; i < n; i++) {
    t.next;
  }
  const last = t.next;
  return [last, t.history.length, t.next * 10];
}

class Dial {
  private lo = 0;
  private hi = 10;
  private level = 0;

  set value(x: number) {
    this.level = Math.min(Math.max(x, this.lo), this.hi);
  }

  get value(): number {
    return this.level;
  }
}

/** A setter that clamps: the value is written, read back, incremented through the setter, and read again. */
export function setterClampsValue(x: number): number {
  const d = new Dial();
  d.value = x;
  d.value = d.value + 1;
  return d.value;
}

class Probe {
  seen: number;

  constructor() {
    this.seen = this.reading();
  }

  reading(): number {
    return 0;
  }
}

class ExtraProbe extends Probe {
  extra: number | undefined = 5;

  reading(): number {
    return this.extra === undefined ? -1 : this.extra;
  }
}

/** The base constructor calls an overridden method before the subclass field initialiser has run. */
export function subclassFieldNotYetSet(x: number): number[] {
  const p = new ExtraProbe();
  return [p.seen, p.extra === undefined ? -2 : p.extra, x];
}

class Scaled {
  constructor(protected k: number) {}

  get scaled(): number {
    return this.k * 2;
  }
}

class Half extends Scaled {
  constructor(x: number) {
    super(x + 1);
  }

  /** `super.scaled` calls the base getter with the subclass instance as `this`. */
  get scaled(): number {
    return super.scaled / 4;
  }
}

/** A super getter read through a subclass whose constructor passes a changed argument to the base. */
export function superGetterAccess(x: number): number {
  return new Half(x).scaled;
}

class Chain0 {
  readonly level: number = 1;
}

class Chain1 extends Chain0 {
  readonly extra: number = 2;
}

class Chain2 extends Chain1 {
  readonly more: number = 3;
}

/** instanceof across a three-level chain, in both directions, and for a value of the base type. */
export function instanceOfChain(n: number): boolean[] {
  const c = new Chain2();
  const b = new Chain1();
  const a = new Chain0();
  return [c instanceof Chain0, c instanceof Chain1, b instanceof Chain2, a instanceof Chain0, a instanceof Chain1, n > 0 ? c instanceof Chain2 : b instanceof Chain0];
}

class Gauge {
  get reading(): number {
    return 1;
  }
}

class SetOnlyGauge extends Gauge {
  private stored = 0;

  /** Redeclaring `reading` with only a setter replaces the inherited accessor pair: the getter is gone. */
  set reading(v: number) {
    this.stored = v;
  }
}

/** A subclass accessor with only a setter: assigning works, and the inherited getter no longer answers. */
export function setterOnlyShadowsGetter(x: number): string {
  const d = new SetOnlyGauge();
  d.reading = x;
  return typeof d.reading;
}

class Accum {
  total = 0;

  add(n: number): this {
    this.total += n;
    return this;
  }
}

/** A method returning `this` chains three calls on a fresh instance; the last call adds a negated argument. */
export function chainingReturnsThis(a: number, b: number): number {
  const acc = new Accum().add(a).add(b * 2).add(-a);
  return acc.total;
}

class Bag {
  items: number[] = [];

  add(n: number): void {
    this.items.push(n);
  }
}

/** A field initialiser creates a fresh array for each instance, so two bags do not share their items. */
export function freshFieldPerInstance(n: number): number[] {
  const a = new Bag();
  const b = new Bag();
  a.add(n);
  a.add(n + 1);
  b.add(n * 2);
  return [a.items.length, b.items.length, a.items[1], b.items[0]];
}
