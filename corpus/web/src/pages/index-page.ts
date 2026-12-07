// Booking page: tool list, reservation form with fee preview, balance and cancellations.
import { ApiFailure, rust } from "../api.js";
import type { NewReservation, Reservation, Tool } from "../generated/api-types.js";
import { createStore } from "../store.js";
import { loadRoutes, startRouter } from "../router.js";
import type { RouteHandler } from "../router.js";
import { parseFlags, weekendDays } from "../settings.js";
import type { FeatureFlags } from "../settings.js";
import { loadWasmFees } from "../fees/wasm-quote.js";
import type { WasmFees } from "../fees/wasm-quote.js";
import { legacyQuote } from "../fees/legacy-quote.js";
import { FeeFlag } from "../fees/flags.js";
import { Format } from "../format.js";
import { byId } from "../dom.js";
import { refusalMessage } from "../refusals.js";
import { upgradeFromAttributes } from "../elements/registry.js";
import "../elements/tool-card.js";
import "../elements/fee-preview.js";
import "../elements/sparkline.js";
import type { ToolCard } from "../elements/tool-card.js";
import type { FeePreview, FeeComparison } from "../elements/fee-preview.js";
import { importFromString } from "../plugins/inline.js";
import type { WorkerReply, WorkerRequest } from "../worker.js";
import { nanoid } from "nanoid";

type PageState = {
  tools: Tool[];
  flags: FeatureFlags;
  weekend: ReadonlySet<number>;
};

const store = createStore<PageState>({
  tools: [],
  flags: parseFlags(undefined),
  weekend: new Set<number>(),
});

let labeler: ((n: number) => string) | undefined;
let worker: Worker | undefined;

export async function boot(doc: Document): Promise<void> {
  upgradeFromAttributes(doc);
  const settings = await rust.settings();
  byId("app-title").textContent = settings["app.title"] ?? "Quarry";
  store.state.flags = parseFlags(settings["feature.flags"]);
  store.state.weekend = weekendDays(settings["fees.weekend_days"] ?? "");
  const banner = await importFromString<{ label(n: number): string }>(
    `export function label(n) { return "Quarry lists " + n + " tools"; }`,
  );
  labeler = banner.label;
  store.subscribe(() => renderTools());
  document.addEventListener("quarry:refresh", () => void loadTools());
  bindForm();
  startRouter(await loadRoutes("./routes.json"), handlers);
  await loadTools();
  await refreshMember();
}

const handlers: Record<string, RouteHandler> = {
  home: () => renderTools(),
  tool: (p) => {
    byId<HTMLSelectElement>("tool-select").value = p.id ?? "";
  },
  quote: () => byId<FeePreview>("fee-preview").scrollIntoView(),
  notFound: () => {
    location.hash = "#/";
  },
};

async function loadTools(): Promise<void> {
  store.state.tools = await rust.tools();
}

function renderTools(): void {
  const tools = store.state.tools;
  const items = tools.map((tool) => {
    const card = document.createElement("quarry-tool-card") as ToolCard;
    card.dataset.element = "quarry-tool-card";
    card.tool = tool;
    const li = document.createElement("li");
    li.append(card);
    return li;
  });
  byId<HTMLUListElement>("tool-list").replaceChildren(...items);
  byId<HTMLSelectElement>("tool-select").replaceChildren(
    ...tools.map((t) => new Option(t.name, String(t.id))),
  );
  byId("banner").textContent = labeler?.(tools.length) ?? "";
}

function bindForm(): void {
  const form = byId<HTMLFormElement>("reserve-form");
  form.addEventListener("input", () => void refreshPreview());
  byId<HTMLInputElement>("member-id").addEventListener("change", () => void refreshMember());
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    void submit(form);
  });
}

async function refreshPreview(): Promise<void> {
  const data = new FormData(byId<HTMLFormElement>("reserve-form"));
  const startsAt = String(data.get("startsAt"));
  const endsAt = String(data.get("endsAt"));
  const tool = store.state.tools.find((t) => t.id === Number(data.get("toolId")));
  const minutes = Format.minutesBetween(startsAt, endsAt);
  if (!tool || !(minutes >= 1)) {
    return;
  }
  const weekendDay = store.state.weekend.has(new Date(startsAt).getDay());
  const flags =
    (data.get("weekend") !== null || weekendDay ? FeeFlag.Weekend : 0) |
    (data.get("waived") !== null ? FeeFlag.Waived : 0);
  let tier: number;
  try {
    tier = (await rust.member(Number(data.get("memberId")))).tier;
  } catch {
    return;
  }
  const comparison = await feeComparison(tool, minutes, tier, flags);
  byId<FeePreview>("fee-preview").show(comparison);
}

async function feeComparison(tool: Tool, minutes: number, tier: number, flags: number): Promise<FeeComparison> {
  const enabled = store.state.flags;
  const wasm: WasmFees | null = enabled.wasmQuote ? await loadWasmFees().catch(() => null) : null;
  const serverCents = await rust
    .quote({ toolClass: tool.toolClass, minutes, tier, flags })
    .then((r) => r.feeCents, () => null);
  return {
    wasmCents: wasm ? wasm.quote(tool.toolClass, minutes, tier, flags) : null,
    serverCents,
    legacyCents: enabled.legacyQuote
      ? legacyQuote(tool.toolClass, minutes, tier, (flags & FeeFlag.Weekend) !== 0)
      : null,
    explain: wasm ? wasm.explain(tool.toolClass, minutes, tier, flags) : "",
  };
}

async function submit(form: HTMLFormElement): Promise<void> {
  const status = byId("reserve-status");
  const data = new FormData(form);
  const startsAt = Format.serverTime(String(data.get("startsAt")));
  const endsAt = Format.serverTime(String(data.get("endsAt")));
  const minutes = await minutesViaWorker(startsAt, endsAt);
  const flags =
    (data.get("weekend") !== null ? FeeFlag.Weekend : 0) | (data.get("waived") !== null ? FeeFlag.Waived : 0);
  const body: NewReservation = {
    toolId: Number(data.get("toolId")),
    memberId: Number(data.get("memberId")),
    startsAt,
    endsAt,
    flags,
  };
  try {
    const booked = await rust.createReservation(body);
    status.textContent = `Booked reservation ${booked.id}: ${minutes} minutes, ${Format.cents(booked.feeCents)}.`;
    await refreshMember();
  } catch (err) {
    status.textContent = failureText(err);
  }
}

async function refreshMember(): Promise<void> {
  const memberId = Number(byId<HTMLInputElement>("member-id").value);
  if (!(memberId > 0)) {
    return;
  }
  try {
    const [balance, reservations] = await Promise.all([
      rust.balance(memberId),
      rust.reservations(memberId),
    ]);
    byId("balance").textContent = Format.cents(balance.balanceCents);
    byId<HTMLUListElement>("my-reservations").replaceChildren(...reservations.map(reservationItem));
  } catch (err) {
    byId("balance").textContent = "unavailable";
    byId("reserve-status").textContent = failureText(err);
  }
}

function reservationItem(r: Reservation): HTMLLIElement {
  const li = document.createElement("li");
  li.dataset.state = r.cancelled ? "cancelled" : "active";
  li.textContent = `#${r.id}: tool ${r.toolId}, ${r.minutes} min, ${Format.cents(r.feeCents)}${r.cancelled ? " (cancelled)" : ""} `;
  if (!r.cancelled) {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = "Cancel";
    button.addEventListener("click", () => void cancel(r.id));
    li.append(button);
  }
  return li;
}

async function cancel(id: number): Promise<void> {
  const status = byId("reserve-status");
  try {
    await rust.cancelReservation(id);
    status.textContent = `Cancelled reservation ${id}.`;
  } catch (err) {
    status.textContent = failureText(err);
  }
  await refreshMember();
}

function failureText(err: unknown): string {
  if (err instanceof ApiFailure) {
    return refusalMessage(err.body?.code, err.body?.error ?? `The server answered HTTP ${err.status}.`);
  }
  return `Request failed: ${String(err)}`;
}

function minutesViaWorker(startsAt: string, endsAt: string): Promise<number> {
  const w = (worker ??= new Worker(new URL("../worker.js", import.meta.url), { type: "module" }));
  const id = nanoid(8);
  return new Promise<number>((resolve, reject) => {
    const onMessage = (event: MessageEvent<WorkerReply>): void => {
      if (event.data.id !== id) {
        return;
      }
      w.removeEventListener("message", onMessage);
      if (event.data.error !== undefined) {
        reject(new Error(event.data.error));
      } else {
        resolve(event.data.minutes ?? 0);
      }
    };
    w.addEventListener("message", onMessage);
    const request: WorkerRequest = { id, startsAt, endsAt };
    w.postMessage(request);
  });
}
