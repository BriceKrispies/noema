// Called through a common entry. Checking only this file's dependencies
// would fold the initializer and both reads under the wrong realm.
export const captured = 'A'.toLowerCase();
export function lower(s: string) { return s.toLowerCase(); }
export function own() { return Object.hasOwn({x: 1}, 'x'); }
