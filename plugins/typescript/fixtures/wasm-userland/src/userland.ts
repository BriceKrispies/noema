// Userland shapes that must not be classified host (WG-6981 adversarial review): a module-level binding named
// `WebAssembly` is the program's own value, and a userland interface named `Instance` with an `exports` member
// is program code. Neither is a host operation.

const WebAssembly = { answer: 41 };

export function shadowAnswer(): number {
  return WebAssembly.answer;
}

export function shadowLocal(): number {
  const wasm = { answer: 43 };
  return wasm.answer;
}

export interface Instance {
  exports: { compute(a: number): number };
}

export function takeInstance(inst: Instance): number {
  return inst.exports.compute(1);
}
