// Admin page: calls the C# service across origins (it allows any origin by design).
import { ApiFailure, dotnet } from "../api.js";
import type { FeeReport, RuleResult, UtilizationRow } from "../api.js";
import { byId } from "../dom.js";
import { zipCsv } from "../export.js";
import { Format } from "../format.js";

let lastUtilization: UtilizationRow[] = [];

function failure(err: unknown): string {
  return err instanceof ApiFailure ? `Service answered HTTP ${err.status}: ${err.body?.error ?? ""}` : `Service unreachable: ${String(err)}`;
}

function fillRows(tbody: HTMLTableSectionElement, rows: (string | number)[][]): void {
  tbody.replaceChildren(
    ...rows.map((cells) => {
      const tr = document.createElement("tr");
      for (const cell of cells) {
        const td = document.createElement("td");
        td.textContent = String(cell);
        tr.append(td);
      }
      return tr;
    }),
  );
}

async function loadUtilization(): Promise<void> {
  try {
    lastUtilization = await dotnet.utilization();
    fillRows(
      byId<HTMLTableElement>("util-table").tBodies[0],
      lastUtilization.map((r) => [r.toolId, r.name, r.reservations, r.minutes]),
    );
  } catch (err) {
    byId("admin-status").textContent = failure(err);
  }
}

async function loadFees(): Promise<void> {
  const memberId = byId<HTMLInputElement>("fee-member").valueAsNumber;
  try {
    const report: FeeReport = await dotnet.memberFees(memberId);
    byId("fee-out").textContent =
      `ledger ${Format.cents(report.ledgerTotalCents)}, recomputed ${Format.cents(report.recomputedCents)}, ` +
      `mismatches: ${report.mismatches.length ? report.mismatches.join(", ") : "none"}`;
  } catch (err) {
    byId("fee-out").textContent = failure(err);
  }
}

async function runMaintenance(): Promise<void> {
  try {
    const results: RuleResult[] = await dotnet.runMaintenance();
    byId("maint-out").textContent = results.map((r) => `${r.rule}: ${r.written}`).join("; ") || "no rules";
  } catch (err) {
    byId("maint-out").textContent = failure(err);
  }
}

function downloadUtilizationZip(): void {
  const rows: (string | number)[][] = [
    ["toolId", "name", "reservations", "minutes"],
    ...lastUtilization.map((r) => [r.toolId, r.name, r.reservations, r.minutes]),
  ];
  const url = URL.createObjectURL(zipCsv("utilization.csv", rows));
  const a = document.createElement("a");
  a.href = url;
  a.download = "utilization.zip";
  a.click();
  URL.revokeObjectURL(url);
}

export function bootAdmin(): void {
  byId("util-btn").addEventListener("click", () => void loadUtilization());
  byId("fee-btn").addEventListener("click", () => void loadFees());
  byId("maint-btn").addEventListener("click", () => void runMaintenance());
  byId("zip-btn").addEventListener("click", downloadUtilizationZip);
  dotnet
    .health()
    .then((h) => (byId("admin-status").textContent = `service ok, ${h.feeVersion}`))
    .catch((err) => (byId("admin-status").textContent = failure(err)));
}
