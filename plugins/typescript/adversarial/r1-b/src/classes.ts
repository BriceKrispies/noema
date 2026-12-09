// Classes: private #fields and #methods, static fields and static blocks, accessors, abstract classes,
// inheritance with super calls, parameter properties and generic classes.

// Construct: private #field and private #method, reachable only through the class's own methods.
class PrivateCounter {
  #count = 0;

  #bump(by: number): void {
    this.#count += by;
  }

  step(by: number): number {
    this.#bump(by);
    return this.#count;
  }
}

/** Private #fields and #methods: `steps` calls of `step(by)` on a fresh counter; returns the last total. */
export function privateFieldCounter(steps: number, by: number): number {
  const c = new PrivateCounter();
  let last = 0;
  for (let i = 0; i < steps; i++) {
    last = c.step(by);
  }
  return last;
}

// Construct: a static field initialised by a static block that runs once when the class is evaluated.
class SquareTable {
  static readonly table: number[] = [];
  static {
    for (let i = 0; i < 8; i++) {
      SquareTable.table.push(i * i);
    }
  }
}

/** Static field and static block: the squares 0..49 built in a static block; -1 outside the table. */
export function staticBlockTable(index: number): number {
  return index >= 0 && index < SquareTable.table.length ? SquareTable.table[index] : -1;
}

// Construct: a get/set accessor pair (`fahrenheit`) over private state, with the setter doing the conversion.
class Temperature {
  #celsius: number;

  constructor(celsius: number) {
    this.#celsius = celsius;
  }

  get fahrenheit(): number {
    return (this.#celsius * 9) / 5 + 32;
  }

  set fahrenheit(f: number) {
    this.#celsius = ((f - 32) * 5) / 9;
  }

  get celsius(): number {
    return this.#celsius;
  }
}

/** Accessors: assigning through the `fahrenheit` setter, reading back the private Celsius state. */
export function accessorRoundTrip(fahrenheit: number): number {
  const t = new Temperature(0);
  t.fahrenheit = fahrenheit;
  return t.celsius;
}

// Construct: an abstract class with an abstract method, a concrete method calling it, and two subclasses.
abstract class Shape {
  abstract area(): number;

  doubled(): number {
    return this.area() * 2;
  }
}

class Square extends Shape {
  private side: number;

  constructor(side: number) {
    super();
    this.side = side;
  }

  area(): number {
    return this.side * this.side;
  }
}

class Rect extends Shape {
  private w: number;
  private h: number;

  constructor(w: number, h: number) {
    super();
    this.w = w;
    this.h = h;
  }

  area(): number {
    return this.w * this.h;
  }
}

/** Abstract class: `doubled()` on a Square or a Rect, chosen by a boolean and held as the abstract type. */
export function abstractShapeDoubled(square: boolean, a: number, b: number): number {
  const shape: Shape = square ? new Square(a) : new Rect(a, b);
  return shape.doubled();
}

// Construct: three-level inheritance where each override calls `super.chain()` and virtual dispatch from the base.
class Base {
  name(): string {
    return "base";
  }

  chain(): string[] {
    return [this.name()];
  }
}

class Mid extends Base {
  override name(): string {
    return "mid";
  }

  override chain(): string[] {
    const parts = super.chain();
    parts.push("mid:" + this.name());
    return parts;
  }
}

class Leaf extends Mid {
  override name(): string {
    return "leaf";
  }

  override chain(): string[] {
    const parts = super.chain();
    parts.push("leaf");
    return parts;
  }
}

/** super calls: the chain built by `Leaf` (or `Mid`) through `super.chain()` and virtual `name()` calls. */
export function superCallChain(useLeaf: boolean): string[] {
  const node: Base = useLeaf ? new Leaf() : new Mid();
  return node.chain();
}

// Construct: parameter properties, `public readonly` and `private readonly` declared in the constructor signature.
class Point {
  constructor(
    public readonly x: number,
    private readonly y: number,
  ) {}

  sum(): number {
    return this.x + this.y;
  }
}

/** Parameter properties: a Point whose fields are declared as constructor parameters; returns [x, x + y]. */
export function parameterPropertyPoint(x: number, y: number): number[] {
  const p = new Point(x, y);
  return [p.x, p.sum()];
}

// Construct: a generic class with a generic method, and a parameter property holding the generic value.
class Box<T> {
  constructor(private readonly value: T) {}

  map<U>(f: (v: T) => U): Box<U> {
    return new Box(f(this.value));
  }

  get(): T {
    return this.value;
  }
}

/** Generic class: `Box<number>` mapped through a generic method to `Box<number>` and unwrapped. */
export function genericBoxMap(n: number): number {
  return new Box(n).map((v) => v * 3).get();
}
