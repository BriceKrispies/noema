import { element } from "./registry.js";
import { css, html } from "../templates.js";
import type { Tool } from "../generated/api-types.js";

const STYLE = css`
  :host { display: block; }
  .card { border: 1px solid #ccc; border-radius: 6px; padding: 0.5rem; }
  .card[data-state="busy"] { opacity: 0.75; }
`;

@element("quarry-tool-card")
export class ToolCard extends HTMLElement {
  #root: ShadowRoot;

  constructor() {
    super();
    this.#root = this.attachShadow({ mode: "open" });
    this.#root.adoptedStyleSheets = [STYLE];
  }

  set tool(tool: Tool) {
    const state = tool.activeReservations > 0 ? "busy" : "free";
    this.#root.innerHTML = html`<a class="card" data-state="${state}" href="./tool.html?id=${tool.id}"><strong>${tool.name}</strong> <span>${tool.location}</span> <span>${tool.activeReservations} active</span></a>`;
  }
}
