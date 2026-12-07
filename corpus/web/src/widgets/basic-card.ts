import { html } from "../templates.js";
import type { Tool } from "../generated/api-types.js";

export function mount(host: HTMLElement, tool: Tool): void {
  const card = document.createElement("article");
  card.className = "tool-card";
  card.innerHTML = html`<h3>${tool.name}</h3><p>${tool.location}</p><p>${tool.activeReservations} active</p>`;
  host.replaceChildren(card);
  host.dataset.widget = "basic-card";
}
