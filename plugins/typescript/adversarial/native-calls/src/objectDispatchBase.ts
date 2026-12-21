export class Shape {
  constructor(public value: number) {
    if (value < 0) throw value;
  }
  read() { return this.value; }
  static code() { return 8; }
}

export class Twin {
  constructor(public value: number) {}
  read() { return this.value + 1; }
  static code() { return 9; }
}
