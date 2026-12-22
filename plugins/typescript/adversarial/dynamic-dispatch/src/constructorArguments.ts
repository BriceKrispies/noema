class RestBase {
  count: number;
  tail: {n: number}[];
  constructor(first: number, ...values: {n: number}[]) {
    this.count = first + values.length;
    this.tail = values;
  }
}
class Forward extends RestBase {}
class Pass extends RestBase {
  constructor(...values: {n: number}[]) {
    super(2, ...values);
  }
}
export function classRest() {
  const x = {n: 1};
  const a = new RestBase(2, x, x);
  x.n = 3;
  return a.count === 4 && a.tail[0] === x && a.tail[1].n === 3;
}
export function implicitForwardRest() {
  const x = {n: 1};
  const a = new Forward(2, x, x);
  return a.count === 4 && a.tail[1] === x;
}
export function reflectRest() {
  const x = {n: 3};
  const a = Reflect.construct(RestBase, [2, x, x, x]);
  return a.count === 5 && a.tail[2] === x;
}
export function explicitForwardRest() {
  const x = {n: 1};
  const a = new Pass(x, x);
  return a.count === 4 && a.tail[0] === x;
}
