// A local Object affects the member helper's descriptor operations, but
// the class-only group does not touch Object.
const Object = { getOwnPropertyDescriptor() { throw 9; } };
function keep(_value: any, _key?: any, _descriptor?: any): void {}
export function member(): number {
  class Local { @keep run() {} }
  return 0;
}
export function classOnly(): number {
  @keep
  class Local {}
  return 1;
}
