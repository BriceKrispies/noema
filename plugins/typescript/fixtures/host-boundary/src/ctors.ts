// Constructions of host globals (WG-6978): `Blob`, `URLSearchParams`, `URL`, `CSSStyleSheet`, `TextDecoder`,
// `FormData` and `Worker` are declared by the DOM library, so each construction and each member call on its result
// is a request across the boundary, answered from the case. The signatures are the declarations'; no constructor
// here is stubbed in Noema — the host answers, and the log is the evidence.

export function blobSize(): number {
  const b = new Blob(["ab", "c"], { type: "text/plain" });
  return b.size;
}

export function searchId(s: string): string {
  const u = new URLSearchParams(s);
  return u.get("id") ?? "none";
}

export function hostOf(u: string): string {
  const x = new URL(u);
  return x.hostname;
}

export function sheetRules(): number {
  const s = new CSSStyleSheet();
  return s.cssRules.length;
}

export function decoderLen(): number {
  const d = new TextDecoder();
  return d.encoding.length;
}

export function formGet(): string {
  const f = new FormData();
  return String(f.get("x") ?? "none");
}

export function workerPost(): void {
  const w = new Worker("w.js", { type: "module" });
  w.postMessage("hi");
}

// The `WebAssembly` namespace as a modelled host global (WG-6978): `instantiate` is a host request (a
// member read, then a call), answered from the case with a settled result record. Compiling the module
// and calling its exports are not modelled here (the Wasm family owns them).
export async function wasmInstance(source: BufferSource): Promise<unknown> {
  const r = await WebAssembly.instantiate(source, {});
  return r.instance;
}
