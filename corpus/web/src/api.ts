// Typed fetch wrappers. Rust server endpoints are same-origin; the C# service is cross-origin.
import type { ApiError, Member, NewReservation, Reservation, Tool } from "./generated/api-types.js";
import type { Availability, Balance } from "./api-contract.js";

export const DOTNET_ORIGIN = "http://127.0.0.1:7411";

export interface HealthReply {
  ok: boolean;
  service: string;
  feeVersion: string;
}

export interface QuoteQuery {
  toolClass: number;
  minutes: number;
  tier: number;
  flags: number;
}

export interface QuoteReply {
  feeCents: number;
}

export interface UtilizationRow {
  toolId: number;
  name: string;
  reservations: number;
  minutes: number;
}

export interface FeeReport {
  memberId: number;
  ledgerTotalCents: number;
  recomputedCents: number;
  mismatches: number[];
}

export interface RuleResult {
  rule: string;
  written: number;
}

export class ApiFailure extends Error {
  constructor(
    readonly status: number,
    readonly body: ApiError | null,
  ) {
    super(`HTTP ${status}`);
    this.name = "ApiFailure";
  }
}

async function parseOrThrow<T>(res: Response): Promise<T> {
  if (!res.ok) {
    let body: ApiError | null = null;
    try {
      body = (await res.json()) as ApiError;
    } catch {
      body = null;
    }
    throw new ApiFailure(res.status, body);
  }
  return (await res.json()) as T;
}

async function getJson<T>(url: string): Promise<T> {
  return parseOrThrow<T>(await fetch(url, { headers: { accept: "application/json" } }));
}

async function sendJson<T>(method: "POST", url: string, body?: unknown): Promise<T> {
  return parseOrThrow<T>(
    await fetch(url, {
      method,
      headers: body === undefined ? {} : { "content-type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
    }),
  );
}

function quotePath(q: QuoteQuery): string {
  return new URLSearchParams({
    class: String(q.toolClass),
    minutes: String(q.minutes),
    tier: String(q.tier),
    flags: String(q.flags),
  }).toString();
}

export const rust = {
  health: () => getJson<HealthReply>("/api/health"),
  tools: () => getJson<Tool[]>("/api/tools"),
  tool: (id: number) => getJson<Tool>(`/api/tools/${id}`),
  member: (id: number) => getJson<Member>(`/api/members/${id}`),
  reservations: (memberId: number) => getJson<Reservation[]>(`/api/reservations?member=${memberId}`),
  createReservation: (body: NewReservation) => sendJson<Reservation>("POST", "/api/reservations", body),
  cancelReservation: (id: number) => sendJson<Reservation>("POST", `/api/reservations/${id}/cancel`),
  quote: (q: QuoteQuery) => getJson<QuoteReply>(`/api/quote?${quotePath(q)}`),
  settings: () => getJson<Record<string, string>>("/api/settings"),
  balance: (memberId: number) => getJson<Balance>(`/api/members/${memberId}/balance`),
  availability: (toolId: number, day: string) =>
    getJson<Availability>(`/api/tools/${toolId}/availability?day=${encodeURIComponent(day)}`),
};

const dn = (path: string): string => `${DOTNET_ORIGIN}${path}`;

export const dotnet = {
  health: () => getJson<HealthReply>(dn("/health")),
  quote: (q: QuoteQuery) => getJson<QuoteReply>(dn(`/quote?${quotePath(q)}`)),
  utilization: () => getJson<UtilizationRow[]>(dn("/reports/utilization")),
  memberFees: (memberId: number) => getJson<FeeReport>(dn(`/reports/fees/${memberId}`)),
  runMaintenance: () => sendJson<RuleResult[]>("POST", dn("/maintenance/run")),
};
