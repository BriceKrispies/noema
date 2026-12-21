let trace = 0;
function mark(_target: any): void { trace = trace * 10 + 4; }
function at(_target: any, _key: any, index: number): void {
  trace = trace * 10 + index + 1;
}

// Both classes import their helpers from the same module. Only one provider
// check should occur, before the first metadata probe.
@mark
class First {
  constructor(@at _n: number) {}
}
@mark
class Second {}

export function readActive(): number { return trace; }
