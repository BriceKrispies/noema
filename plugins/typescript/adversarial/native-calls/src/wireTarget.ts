export class WireValue {
  n: number;
  constructor(head: number, ...rest: number[]) { this.n = head + rest.length; }
}
