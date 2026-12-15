#!/usr/bin/env python3
"""The landing check of the specification (WG-6860): every change to `spec/` or `tools/` runs this before it lands.

    python tools/landing.py            # all steps, stops nothing: every failing step is reported
    python tools/landing.py --fast     # without the roots check (the translation of the whole specification)
    python tools/landing.py --allow-unlanded-pin   # the pinned Noema commit is not on the Noema master yet (a warning, not a finding)

Steps, each a command run from the repository root:

  specval          `tools/specval.py --check`: identifiers, references, sections, forms
  noema-forms      `tools/noema_forms.py --selftest`
  specval-checks   `tools/specval_checks.py --selftest`
  routes           `tools/routes.py --check`: every interactive node id of the view definitions has a row in the route table of
                   `spec/architecture/runtime.md` section 2.2a and every row is produced by some node (WG-6947); the table is
                   `spec/architecture/runtime.md` section 2.2a (WG-6872); `tools/routes.py --dump FILE` is the same check on a view dump
                   of the running application and belongs to the coordinator's build check (the e2e scenario `ui/dock-tabs` runs it)
  prose-rule       `tools/prose_rule.py --check` (WG-6948): every sentence of the pilot manifest `docs/prose-pilot-claims.jsonl` ends in a
                   `[checks: ..]` tag whose ids exist (or an `[unchecked: ..]` tag), and the sentence is still in its file
  prose-checks     `tools/prose_checks.py --check`: the typed prose checks of `tools/prose_checks/*.json` (a reference, a restatement,
                   a mapping) hold; an entry flagged `expected_fail` must still fail (it is a defect of the text to fix)
  semantic         `tools/semantic_check.py`: the semantic inventory of the owner's reference look
                   (`spec/frontend/mockups/reference/pixel-edit-top-left.yaml`, WG-6898) against the view definitions: with the
                   roots step, against the translation that step keeps (the definitions as Noema holds them); with `--fast`,
                   against the specification's own definitions.  The same inventory is checked against a running application's
                   view dump by `tools/layout_check.py`
  interactions     `tools/interactions.py --check`: every interaction a drawn panel states (click, Ctrl- and Shift-click, drag,
                   F2) is tagged with a row of its `### Interaction routes` table, which names the node's id expression and
                   its handler in the route table, or the task that tracks the gap (WG-6947)
  icons            `tools/eidovra-icon/glyph_table.py check`: every tool and interface glyph of `icons.md` section 7.2 is a
                   drawing (there is no placeholder glyph, WG-6874); an icon without a drawn script refuses, naming it
  translate        `tools/eidovra-spec/translate.py selftest`
  store-commit     `tools/eidovra-spec/landing_store.py` (WG-6998, WG-7016) commits the specification's notes and every unit
                   of the translation the roots step kept into a store, as one chain of items; it restores the store as of the longest
                   unchanged prefix of the chain from a checkpoint (keyed by the Noema pin, the scripts and the items) and commits the
                   rest, so a landing that adds an id or edits a file commits the items from there on; `--all` (run the script by hand)
                   commits everything. A translation the store refuses (a name it does not hold, a type error) fails here, not at the
                   application build
  noema-pin        `tools/eidovra-spec/noema_pin.py --check` (WG-6973): the Noema commit of `tools/eidovra-spec/noema-pin.txt` is on the
                   Noema master, a noema-lang is built from it, `std-ui-types.txt` equals the std types it prints, and every note kind
                   the translation emits is accepted by it; any disagreement is a named `REFUSED noema-pin.<finding>`.
                   `--allow-unlanded-pin` downgrades only `not-on-master` to a warning (the change that pins a not yet landed commit)
  roots            `tools/eidovra-spec/translate.py roots-check`: translates the whole specification and fails when the application
                   roots (`app.init`, `app.step`, `app.view`) or the layout rule (`view.tree_clear_in`, `view.palette_clear_in`,
                   REQ-UI-112) reach a hole or a name no unit defines, that is when the specification cannot be emitted or
                   the rule cannot be translated

Landing cannot catch a panel that overflows or overlaps: it translates and checks the specification, and nothing in it
evaluates a view. That is `tools/layout_check.py --exe BUILD`, which the coordinator runs on every build (it runs the host's
`expect layout` over the frame at 1920x1080, 1366x768 and 1024x640).

Exit status 0 when every step passes. The wall time of each step is printed.
"""
from __future__ import annotations

import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PY = sys.executable
STEPS = [
    ("specval", [PY, "tools/specval.py", "--check"]),
    ("routes", [PY, "tools/routes.py", "--check"]),
    ("noema-forms", [PY, "tools/noema_forms.py", "--selftest"]),
    ("specval-checks", [PY, "tools/specval_checks.py", "--selftest"]),
    ("prose-rule", [PY, "-I", "tools/prose_rule.py", "--check"]),
    ("prose-rule-selftest", [PY, "-I", "tools/prose_rule.py", "--selftest"]),
    ("prose-checks", [PY, "-I", "tools/prose_checks.py", "--check"]),
    ("prose-checks-selftest", [PY, "-I", "tools/prose_checks.py", "--selftest"]),
    ("interactions", [PY, "tools/interactions.py", "--check"]),
    ("interactions-selftest", [PY, "tools/interactions.py", "--selftest"]),
    ("icons", [PY, "tools/eidovra-icon/glyph_table.py", "check"]),
    ("translate", [PY, "-I", "tools/eidovra-spec/translate.py", "selftest"]),
    ("semantic-selftest", [PY, "tools/semantic_check.py", "--selftest"]),
    ("roots", [PY, "-I", "tools/eidovra-spec/translate.py", "roots-check", "--out", "{nl}"]),
    ("semantic", [PY, "tools/semantic_check.py", "--nl", "{nl}"]),
    ("store-commit", [PY, "-I", "tools/eidovra-spec/landing_store.py", "--translation", "{nl}"]),
    ("noema-pin", [PY, "-I", "tools/eidovra-spec/noema_pin.py", "--check"]),
]


def main() -> int:
    import tempfile
    fast = "--fast" in sys.argv[1:]
    skip = {"roots", "semantic", "store-commit"} if fast else set()
    nl = tempfile.mkdtemp(prefix="eid-landing-nl-")
    failed = []
    t_all = time.time()
    steps = STEPS + ([("semantic-spec", [PY, "tools/semantic_check.py", "--spec"])] if fast else [])
    # the noema-pin step reads the translation the roots step wrote into nl
    for name, cmd in steps:
        if name in skip:
            continue
        cmd = [c.replace("{nl}", nl) for c in cmd]
        if name == "noema-pin":
            if "roots" not in skip:
                cmd = cmd + ["--translation", nl]
            if "--allow-unlanded-pin" in sys.argv[1:]:
                cmd = cmd + ["--allow-unlanded-pin"]
        t = time.time()
        p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace")
        dt = time.time() - t
        status = "ok" if p.returncode == 0 else "FAILED"
        print(f"{name:15s} {status:6s} {dt:6.1f} s")
        if p.returncode != 0:
            failed.append(name)
            out = (p.stdout + p.stderr).strip().splitlines()
            for ln in out[-40:]:
                print("    " + ln)
    print(f"landing: {'ok' if not failed else 'FAILED: ' + ', '.join(failed)} ({time.time() - t_all:.1f} s)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
