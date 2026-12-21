// Instantiation succeeds. The first abrupt completion must stop evaluation
// before the unrepresented namespace body, even through a side-effect import.
export function marker() { return 0; }
throw 17;
