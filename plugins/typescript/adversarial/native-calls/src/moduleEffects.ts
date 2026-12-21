// Module evaluation must sequence argument effects before the constructor
// and retain the identity shared by the static block and the reader.
let calls = 0;
function mark(): string {
  calls++;
  return "boot";
}
const boot = Error(mark());
const first = calls;
calls = 3;

let shared = {n: 1};
const alias = shared;
class Install {
  static { alias.n = 4; }
}

export function moduleError(): boolean {
  return first === 1 && calls === 3 && boot.name === "Error" && boot.message === "boot";
}
export function moduleAlias(): boolean {
  return shared.n === 4 && alias === shared;
}
export function errorExit(): boolean {
  try { throw RangeError("bad"); }
  catch (e) { return e instanceof RangeError && e.message === "bad"; }
}
function through(Error: (s: string) => string) { return Error("wrapped"); }
export function errorShadow(): boolean {
  return through(x => x) === "wrapped";
}
export function errorOptions() {
  return Error("bad", {cause: 42}).message;
}
export function errorCoercion() {
  const message: any = {toString() { return "custom"; }};
  return TypeError(message).message;
}
