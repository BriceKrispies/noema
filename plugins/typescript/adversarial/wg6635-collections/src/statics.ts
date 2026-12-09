// Static fields and static blocks run once, in order, when the class is defined.

class Squares {
  static readonly table: number[] = [];
  static a = 1;
  static b = Squares.a + 1;
  static c = 0;
  static {
    for (let i = 0; i < 6; i++) {
      Squares.table.push(i * i);
    }
    Squares.c = Squares.b * 10;
  }
  static d = Squares.c + Squares.table.length;
}

/** The table filled by the static block, the fields initialised in order, and a field that follows the block. */
export function staticBlockTable(index: number): number {
  return index >= 0 && index < Squares.table.length ? Squares.table[index] : -(Squares.a + Squares.b + Squares.c + Squares.d);
}

class Counter {
  static count = 5;
  static bump(by: number): number {
    Counter.count += by;
    return Counter.count;
  }
}

/** A static field changed through a static method (restored, so one call leaves no mark on the next). */
export function staticMutation(by: number): number {
  const during = Counter.bump(by);
  Counter.count -= by;
  return during * 100 + Counter.count;
}
