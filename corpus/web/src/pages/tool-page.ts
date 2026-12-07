// One tool: its widget, its day availability grid, and its booking link.
import { ApiFailure, rust } from "../api.js";
import { slotGrid, utcDay } from "../availability.js";
import { byId } from "../dom.js";
import { refusalMessage } from "../refusals.js";
import { loadWidget } from "../widgets/load.js";
import { upgradeFromAttributes } from "../elements/registry.js";
import "../elements/tool-card.js";
import type { ToolCard } from "../elements/tool-card.js";

export async function bootTool(doc: Document): Promise<void> {
  upgradeFromAttributes(doc);
  const toolId = Number(new URLSearchParams(location.search).get("id") ?? "0");
  const day = byId<HTMLInputElement>("day");
  day.value = day.value || utcDay();
  day.addEventListener("change", () => void showAvailability(toolId));
  try {
    const [tool, settings] = await Promise.all([rust.tool(toolId), rust.settings()]);
    const card = document.querySelector<ToolCard>("quarry-tool-card");
    if (card) {
      card.tool = tool;
    }
    const host = byId("widget-host");
    const fallback = settings["ui.widgets.default"] ?? "basic-card";
    const { name, module } = await loadWidget(tool.widget, fallback);
    host.dataset.widget = name;
    module.mount(host, tool);
    byId("tool-title").textContent = tool.name;
  } catch (err) {
    byId("tool-title").textContent = err instanceof ApiFailure ? refusalMessage(err.body?.code, `Tool ${toolId} could not be loaded.`) : String(err);
  }
  await showAvailability(toolId);
}

async function showAvailability(toolId: number): Promise<void> {
  const grid = byId("slot-grid");
  const status = byId("availability-status");
  const day = byId<HTMLInputElement>("day").value;
  try {
    const answer = await rust.availability(toolId, day);
    grid.replaceChildren(
      ...slotGrid(answer.freeSlots).map((cell) => {
        const span = document.createElement("span");
        span.className = "slot";
        span.dataset.state = cell.free ? "free" : "busy";
        span.textContent = cell.slot;
        span.title = cell.free ? "free" : "booked";
        return span;
      }),
    );
    status.textContent = `${answer.freeSlots.length} free slots on ${answer.day}.`;
  } catch (err) {
    grid.replaceChildren();
    status.textContent = err instanceof ApiFailure ? refusalMessage(err.body?.code, "Availability is unavailable.") : String(err);
  }
}
