// Two distinct lookups, including the receiver of the first method.
// Replacing the namespace while evaluating the argument is observable.
export function invoke() {
  return (hooks['rec\u006frd'])(hooks.status);
}
export function bracket() {
  return globalThis['switchValue'];
}
export function write() {
  globalThis['switchValue'] = 7;
  return globalThis.switchValue;
}
export function catchSet() {
  try {
    globalThis['switchValue'] = 7;
    return 0;
  } catch (e) {
    return e === 3 ? 1 : 2;
  }
}
export function shadow() {
  const hooks = {status: 9};
  const globalThis = {switchValue: 3};
  const v: TypeOnly.Tag = hooks['status'];
  return v - globalThis['switchValue'];
}
export function changed() {
  return hooks === hooks ? 1 : 0;
}
// An ECMAScript declaration is not a host grant.
export function library() {
  return globalThis['Object'];
}
