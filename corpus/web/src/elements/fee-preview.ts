import { element } from "./registry.js";
import { html } from "../templates.js";
import { Format } from "../format.js";

export interface FeeComparison {
  wasmCents: number | null;
  serverCents: number | null;
  legacyCents: number | null;
  explain: string;
}

// Declaration merging: a later note field on the same interface.
export interface FeeComparison {
  note?: string;
}

@element("quarry-fee-preview")
export class FeePreview extends HTMLElement {
  show(c: FeeComparison): void {
    const wasm = c.wasmCents === null ? "off" : c.wasmCents < 0 ? `refused (${c.wasmCents})` : Format.cents(c.wasmCents);
    const server = c.serverCents === null ? "refused" : Format.cents(c.serverCents);
    const legacy = c.legacyCents === null ? "off" : Format.cents(c.legacyCents);
    const differs = c.legacyCents !== null && c.legacyCents !== c.serverCents;
    this.dataset.state = differs ? "differs" : "agree";
    this.innerHTML = html`<p>Server: ${server}</p><p>Wasm rule: ${wasm}</p><p>Legacy formula: ${legacy}</p><p class="hint">${c.explain}</p>${c.note ?? ""}`;
  }
}

declare global {
  interface HTMLElementTagNameMap {
    "quarry-fee-preview": FeePreview;
  }
}
