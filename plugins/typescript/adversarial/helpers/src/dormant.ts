function mark(_target: any): void {}

// The generated helper import must link even if this function is never called.
export function dormant(): number {
  @mark
  class Never {}
  return 0;
}

export function readDormant(): number { return 7; }
