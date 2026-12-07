// Hash router. The route table is a JSON file (web/routes.json); handlers are looked up by name.

export interface RouteEntry {
  pattern: string;
  handler: string;
  title?: string;
}

export type RouteHandler = (params: Readonly<Record<string, string>>) => void;

export interface RouteMatch {
  entry: RouteEntry;
  params: Record<string, string>;
}

export async function loadRoutes(url: string): Promise<RouteEntry[]> {
  const res = await fetch(url);
  if (!res.ok) {
    throw new Error(`routes ${url}: HTTP ${res.status}`);
  }
  return (await res.json()) as RouteEntry[];
}

export function matchRoute(routes: readonly RouteEntry[], path: string): RouteMatch | null {
  const got = path.split("/").filter(Boolean);
  for (const entry of routes) {
    if (entry.pattern.endsWith("/*")) {
      return { entry, params: {} };
    }
    const want = entry.pattern.split("/").filter(Boolean);
    if (want.length !== got.length) {
      continue;
    }
    const params: Record<string, string> = {};
    let ok = true;
    for (let i = 0; i < want.length; i++) {
      const seg = want[i];
      if (seg.startsWith(":")) {
        params[seg.slice(1)] = decodeURIComponent(got[i]);
      } else if (seg !== got[i]) {
        ok = false;
        break;
      }
    }
    if (ok) {
      return { entry, params };
    }
  }
  return null;
}

export function startRouter(
  routes: readonly RouteEntry[],
  handlers: Readonly<Record<string, RouteHandler>>,
): void {
  const dispatch = (): void => {
    const path = location.hash.replace(/^#/, "") || "/";
    const hit = matchRoute(routes, path);
    if (hit?.entry.title) {
      document.title = `${hit.entry.title} · Quarry`;
    }
    const handler = hit ? handlers[hit.entry.handler] : handlers["notFound"];
    if (!handler) {
      console.warn(`no handler for route ${path}`);
      return;
    }
    handler(hit?.params ?? {});
  };
  addEventListener("hashchange", dispatch);
  dispatch();
}
