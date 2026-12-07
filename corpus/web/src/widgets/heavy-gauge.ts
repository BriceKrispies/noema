import { html } from "../templates.js";
import type { Tool } from "../generated/api-types.js";

export function mount(host: HTMLElement, tool: Tool): void {
  const pct = Math.min(100, Math.round((tool.activeReservations / 10) * 100));
  host.dataset.level = pct > 70 ? "high" : "low";
  host.innerHTML = html`<meter min="0" max="100" value="${pct}">${pct}%</meter><span class="gauge-fill" style="width:${pct}%"></span>`;
}
