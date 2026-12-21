function boom(): {x: number} { throw 1; }
let {x} = boom();
throw 2;
export function patternEntry() { return 99; }
