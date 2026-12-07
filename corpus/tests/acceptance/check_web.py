"""Frontend claims: the pages the server renders, the widget fallback, the wasm preview module."""
import json
import re
import urllib.error
import urllib.request

from support import FEE_TABLE, Fail, check, node_run, quote_answer

PAGES = ["/", "/app/index.html", "/app/tool.html", "/app/admin.html", "/pages/dashboard"]
DEFAULT_WIDGET_SETTING = "ui.widgets.default"


def fetch(url):
    """GET following redirects. Returns (status, final URL, body text)."""
    try:
        with urllib.request.urlopen(url, timeout=15) as r:
            return r.status, r.geturl(), r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.geturl(), e.read().decode("utf-8", "replace")


def bootstrap_json(body):
    for m in re.finditer(r"<script([^>]*)>(.*?)</script>", body, re.S):
        attrs = m.group(1)
        if re.search(r'\bid\s*=\s*"bootstrap"', attrs) and 'type="application/json"' in attrs.replace("'", '"'):
            return m.group(2)
    return None


def pages_serve(env):
    problems = []
    dashboard = None
    for path in PAGES:
        st, final, body = fetch(env.server_url + path)
        if path == "/":
            # The contract makes "/" a redirect to /app/index.html. The claim asks for an answer of 200,
            # so the redirect is followed and the page it lands on must be served.
            if not final.endswith("/app/index.html"):
                problems.append(f"/ ended at {final}, expected /app/index.html")
            if st != 200:
                problems.append(f"/ (after redirect) answered {st}")
            continue
        if st != 200:
            problems.append(f"{path} answered {st}")
        if path == "/pages/dashboard":
            dashboard = body
    check(not problems, "; ".join(problems))

    raw = bootstrap_json(dashboard or "")
    check(raw is not None, "/pages/dashboard has no <script type=\"application/json\" id=\"bootstrap\"")
    try:
        boot = json.loads(raw)
    except ValueError as e:
        raise Fail(f"bootstrap JSON does not parse: {e}")
    check(isinstance(boot, dict) and "settings" in boot and "tools" in boot,
          f"bootstrap holds keys {sorted(boot) if isinstance(boot, dict) else type(boot).__name__}, "
          f"expected settings and tools")
    st, settings, txt = env.api.get("/api/settings")
    check(st == 200 and boot["settings"] == settings,
          f"bootstrap settings differ from /api/settings: {str(boot['settings'])[:160]}")
    st, tools, txt = env.api.get("/api/tools")
    boot_ids = [t.get("id") for t in boot["tools"]] if isinstance(boot["tools"], list) else None
    check(st == 200 and boot_ids == [t["id"] for t in tools],
          f"bootstrap tool ids {boot_ids} differ from /api/tools")


def widget_fallback(env):
    load = env.web / "dist" / "widgets" / "load.js"
    check(load.exists(), f"{load} is missing: run the frontend build (tsc -p web/tsconfig.json)")
    widgets_dir = env.web / "dist" / "widgets"
    available = sorted(p.stem for p in widgets_dir.glob("*.js") if p.stem != "load")
    check(available, f"no widget modules in {widgets_dir}")
    st, settings, txt = env.api.get("/api/settings")
    check(st == 200 and isinstance(settings, dict) and DEFAULT_WIDGET_SETTING in settings,
          f"GET /api/settings has no {DEFAULT_WIDGET_SETTING}: {st} {txt[:120]!r}")
    default = settings[DEFAULT_WIDGET_SETTING]
    check(default in available, f"default widget {default!r} is not a module in {available}")

    st, tools, txt = env.api.get("/api/tools")
    check(st == 200 and isinstance(tools, list), f"GET /api/tools: {st} {txt[:120]!r}")
    tool_widgets = [(t["id"], t["widget"]) for t in tools]
    names = [w for _, w in tool_widgets] + [None, "ghost-widget"] + available
    out = node_run("widget_resolve.mjs", {
        "module": str(load), "names": names, "available": available, "defaultName": default})
    results = out["results"]
    check(len(results) == len(names), f"resolveWidgetName answered {len(results)} of {len(names)} names")

    bad = []
    for name, got in zip(names, results):
        want = name if (name is not None and name in available) else default
        if got != want or got not in available:
            bad.append(f"{name!r} resolved to {got!r}, expected {want!r}")
    check(not bad, "widget resolution: " + "; ".join(bad))


def preview_matches_server(env):
    module = env.web / "dist" / "fees" / "wasm-quote.js"
    check(module.exists(), f"{module} is missing: run the frontend build (tsc -p web/tsconfig.json)")
    inputs = [list(row[:4]) for row in FEE_TABLE]
    out = node_run("wasm_preview.mjs", {"points": inputs}, [module, env.wasm_path])
    values = out["values"]
    check(len(values) == len(inputs), f"preview answered {len(values)} of {len(inputs)} quotes")
    bad = []
    for (c, m, t, f), got in zip(inputs, values):
        want = quote_answer(*env.api.get(f"/api/quote?class={c}&minutes={m}&tier={t}&flags={f}"))
        if got != want:
            bad.append(f"({c},{m},{t},{f}) preview {got}, server {want}")
    check(not bad, f"preview export {out.get('export')} disagrees with the server on {len(bad)} rows: " + "; ".join(bad))


CHECKS = {
    "web.pages-serve": pages_serve,
    "web.widget-fallback": widget_fallback,
    "web.preview-matches-server": preview_matches_server,
}
