// Hand-written loader for quarry_fees.wasm (no wasm-bindgen). The i64 result of
// quarry_fee_quote arrives as a BigInt and is converted to a number here; negative
// values are the rule's error codes. No DOM access at module top level, so the compiled
// module also runs in node (instantiateFees takes the bytes or a Response).

export interface WasmFees {
  quote(toolClass: number, minutes: number, tier: number, flags: number): number;
  explain(toolClass: number, minutes: number, tier: number, flags: number): string;
}

interface QuarryFeeExports {
  readonly memory: WebAssembly.Memory;
  quarry_fee_quote(toolClass: number, minutes: number, tier: number, flags: number): bigint;
  quarry_fee_explain(
    toolClass: number,
    minutes: number,
    tier: number,
    flags: number,
    ptr: number,
    len: number,
  ): number;
  quarry_alloc(len: number): number;
  quarry_free(ptr: number, len: number): void;
}

const WASM_URL = "/app/wasm/quarry_fees.wasm";
const EXPLAIN_CAPACITY = 256;

export async function instantiateFees(
  source: BufferSource | Response | Promise<Response>,
): Promise<WasmFees> {
  let instance: WebAssembly.Instance;
  if (source instanceof ArrayBuffer || ArrayBuffer.isView(source)) {
    ({ instance } = await WebAssembly.instantiate(source, {}));
  } else {
    ({ instance } = await WebAssembly.instantiateStreaming(source, {}));
  }
  const ex = instance.exports as unknown as QuarryFeeExports;
  return {
    quote: (toolClass, minutes, tier, flags) =>
      Number(ex.quarry_fee_quote(toolClass, minutes, tier, flags)),
    explain(toolClass, minutes, tier, flags) {
      const ptr = ex.quarry_alloc(EXPLAIN_CAPACITY);
      try {
        const n = ex.quarry_fee_explain(toolClass, minutes, tier, flags, ptr, EXPLAIN_CAPACITY);
        // Read the view after the call: a call may have grown the memory.
        const bytes = new Uint8Array(ex.memory.buffer, ptr, Math.min(n, EXPLAIN_CAPACITY));
        return new TextDecoder().decode(bytes);
      } finally {
        ex.quarry_free(ptr, EXPLAIN_CAPACITY);
      }
    },
  };
}

let loading: Promise<WasmFees> | undefined;

/** Browser path: the module is served by the Rust server under /app/wasm/. */
export function loadWasmFees(url: string = WASM_URL): Promise<WasmFees> {
  loading ??= instantiateFees(fetch(url));
  return loading;
}
