import type { Tool } from "../generated/api-types.js";

// Every widget module exports mount(host, tool).
export interface WidgetModule {
  mount(host: HTMLElement, tool: Tool): void;
}
