// WebAssembly exports as foreign calls (WG-6981): `instantiate` is a host operation over the recorded module
// bytes (the loader's argument), and `instance.exports` is a record of foreign functions typed by the interface
// below; an `i64` result arrives as a JS BigInt.

interface ComputeExports {
  readonly memory: WebAssembly.Memory;
  compute(a: number, b: number): bigint;
  alloc(len: number): number;
  release(ptr: number, len: number): void;
}

export interface Computer {
  run(a: number, b: number): number;
}

export async function loadComputer(source: BufferSource): Promise<Computer> {
  const { instance } = await WebAssembly.instantiate(source, {});
  const ex = instance.exports as unknown as ComputeExports;
  return {
    run: (a, b) => Number(ex.compute(a, b)),
  };
}

export async function computeOnce(source: BufferSource, a: number, b: number): Promise<number> {
  const { instance } = await WebAssembly.instantiate(source, {});
  const ex = instance.exports as unknown as ComputeExports;
  return Number(ex.compute(a, b));
}

export async function computeStreaming(source: Response, a: number, b: number): Promise<number> {
  const { instance } = await WebAssembly.instantiateStreaming(source, {});
  const ex = instance.exports as unknown as ComputeExports;
  const ptr = ex.alloc(16);
  try {
    return Number(ex.compute(a + ptr, b));
  } finally {
    ex.release(ptr, 16);
  }
}
