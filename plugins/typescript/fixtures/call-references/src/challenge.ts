interface Meter {
  base: number;
  read(this: Meter, amount: number): number;
}

function meter(base: number): Meter {
  return {
    base,
    read(amount) {
      return this.base + amount;
    },
  };
}

export function direct(): number {
  return meter(8).read(3);
}

export function grouped(): number {
  const box = meter(10);
  return (box.read)(3);
}

export function detached(): number {
  const first = meter(5);
  const second = meter(20);
  const read = first.read;
  return read.call(second, 3);
}

function key(log: string[]): "read" {
  log.push("k");
  return "read";
}

function replace(box: Meter, log: string[]): number {
  log.push("a");
  box.base = 10;
  box.read = () => 99;
  return 2;
}

export function computed(): string {
  const box = meter(4);
  const log: string[] = [];
  const count = box[key(log)](replace(box, log));
  return log.join("") + ":" + count + "/" + box.read(0);
}

interface OptionalMeter {
  base: number;
  read?: (this: OptionalMeter, amount: number) => number;
}

function readOptional(this: OptionalMeter, amount: number): number {
  return this.base + amount;
}

function bump(box: OptionalMeter, log: string[]): number {
  log.push("a");
  box.base += 3;
  return 2;
}

export function optional(mode: number): string {
  const log: string[] = [];
  const box: OptionalMeter | undefined = mode === 0 ? undefined : {
    base: 7,
    read: mode === 1 ? undefined : readOptional,
  };
  const count = box?.[key(log)]?.(bump(box, log));
  return log.join("") + ":" + (count ?? "-");
}

export function computedChoice(subtract: boolean): number {
  const acc = {
    seed: 20,
    plus(x: number) { return this.seed + x; },
    minus(x: number) { return this.seed - x; },
  };
  const op = subtract ? "minus" : "plus";
  return (acc[op])(3);
}

export function combine(this: void, x: number, y: number): number {
  return x * 10 + y;
}

export function directErased(): number {
  return combine(2, 5);
}
