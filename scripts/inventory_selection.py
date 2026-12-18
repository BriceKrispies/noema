"""Select local public definitions in a trusted MinGW LLD deployment (WG-7191).

LLD's section map names direct inputs by path but archive members by basename.
The independent 'Loaded ... for ...' trace must identify exactly one offer.
The PE symbol table fixes live addresses. Startup REL32 operands are checked
in the actual image, including the two redirects through noema_entry.o.
"""
from __future__ import annotations

from collections import defaultdict
import hashlib
import json
from pathlib import Path
import re
import struct

from inventory_native import _digest, _llvm, _observe, _sha, _sidecar
from inventory_store import require


ROOTS = {
    "noema.exe": "NoemaDist.Main",
    "noema-lean-index.exe": "LeanElab.Exporter",
    "noema-lean-batch.exe": "NoemaShell.LeanBatch",
    "noema-ingest.exe": "NoemaShell.IngestMain",
}
WRAPPER = "ffi/noema_entry.o"
AUTO = "initialize_noema_NoemaShell_AutoTelemetry"
WRAPS = ("lean_io_mark_end_initialization", "lean_run_main")
_LOAD = re.compile(r"\bLoaded ([^()\r\n]+)\(([^()\r\n]+)\) for (.+)$")
_RELOC = re.compile(rb"([0-9a-f]+)\s+IMAGE_REL_AMD64_REL32\s+(\S+)")


def _loads(report, definitions, log):
    """Index archive occurrences separately, even for objects also given directly."""
    archives = {}
    offers = {}
    for job in report["jobs"][1:]:
        archive = Path(job["path"]).name
        require(archive not in archives, f"ambiguous archive basename {archive}")
        archives[archive] = job["path"]
        for obj in job["inputs"]:
            key = archive, Path(obj).name
            require(key not in offers, f"ambiguous archive member {key}")
            offers[key] = obj
    extracted, members = [], {}
    for record in log:
        for line in record["message"].splitlines():
            match = _LOAD.search(line)
            if not match or match[1] not in archives:
                continue
            archive, name, reason = match.groups()
            obj = offers.get((archive, name))
            require(obj and name not in members and reason in definitions[obj],
                    f"unbound or ambiguous extraction {archive}({name}) for {reason}")
            members[name] = obj
            extracted.append(dict(archive=archives[archive], object=obj, symbol=reason))
    loaded = {(row["archive"], row["object"]) for row in extracted}
    discarded = [[archives[a], obj] for (a, _), obj in offers.items()
                 if (archives[a], obj) not in loaded]
    return members, extracted, discarded


def _pe(exe):
    """Read the PE32+ base and the file mapping for the executable text section."""
    with exe.open("rb") as stream:
        def read(size):
            data = stream.read(size)
            require(len(data) == size, "truncated PE header")
            return data

        dos = read(64)
        require(dos[:2] == b"MZ", "missing DOS header")
        stream.seek(struct.unpack_from("<I", dos, 60)[0])
        header = read(24)
        require(header[:6] == b"PE\0\0\x64\x86", "expected x86-64 PE image")
        optional = read(struct.unpack_from("<H", header, 20)[0])
        require(len(optional) >= 32 and optional[:2] == b"\x0b\x02", "expected PE32+ header")
        base = struct.unpack_from("<Q", optional, 24)[0]
        sections = [read(40) for _ in range(struct.unpack_from("<H", header, 6)[0])]
        text = [s for s in sections if s[:8] == b".text\0\0\0"]
        require(len(text) == 1 and struct.unpack_from("<I", text[0], 36)[0] & 0x20000000,
                "missing or ambiguous executable text")
        rva, size, offset = struct.unpack_from("<III", text[0], 12)
        require(offset + size <= exe.stat().st_size, "invalid PE text range")
        return base, (rva, size, offset)


def _live(raw, base, definitions):
    """Use image addresses, retaining only public local definitions and runtime targets."""
    offered = set().union(*definitions.values())
    live, external = {}, hashlib.sha256()
    count = 0
    for line in raw.splitlines():
        symbol, code, value, *_ = line.decode().split()
        # COFF refptr cells may be coalesced with an external library's copy.
        if symbol not in offered or symbol.startswith(".refptr."):
            require(not symbol.startswith(("lp_noema_", "initialize_noema_", "noema_", "__wrap_")),
                    f"unoffered local symbol {symbol}")
            external.update(line + b"\n")
            count += 1
            if symbol not in WRAPS:
                continue
        require(symbol not in live, f"duplicate public definition {symbol}")
        live[symbol] = int(value, 16) - base
    return live, dict(contract="MinGW external definitions and linker cells",
                      count=count, symbolsSha256=external.hexdigest())


def _mapped(lines, direct, members, definitions, live, entry):
    """Read LLD's output / input / symbol levels, preserving provider identity.

    LLD can print one symbol repeatedly for references to the same definition.
    Only repetitions in the same input section at the same RVA are equivalent.
    """
    require(next(lines, b"").split() == b"Address Size Align Out In Symbol".split(),
            "invalid LLD section map")
    provider, locations, sections, contributing = {}, {}, {}, set()
    chunk = None
    for ordinal, line in enumerate(lines, 2):
        require(len(line) > 24 and line[8:9] == line[17:18] == line[23:24] == b" ",
                f"invalid LLD map row {ordinal}")
        if line[24:40] == b" " * 16:
            if not chunk:
                continue
            symbol = line[40:].rstrip().decode()
            obj, section, start, size, index = chunk
            if symbol not in live:
                require(symbol not in definitions[obj] or symbol.startswith(".refptr."),
                        f"mapped definition absent from image {symbol}")
                continue
            rva = int(line[:8], 16)
            require(symbol in definitions[obj] and start <= rva < start + size and live[symbol] == rva,
                    f"wrong provider or RVA for {symbol} in {obj}")
            require(locations.setdefault(symbol, index) == index, f"multiple providers for {symbol}")
            provider[symbol] = obj
        elif line[24:32] == b" " * 8:
            name, sep, suffix = line[32:].rstrip().decode().partition(":(")
            require(sep and suffix.endswith(")"), f"invalid LLD input at {ordinal}")
            name = name.replace("\\", "/")
            obj = members.get(name)
            if "/.lake/build/" in name:
                obj = name.rsplit("/.lake/build/", 1)[1]
                require(obj in direct, f"unknown direct map input {name}")
            chunk = None
            if obj is not None:
                start, size = int(line[:8], 16), int(line[9:17], 16)
                section = suffix[:-1]
                chunk = obj, section, start, size, ordinal
                if size:
                    contributing.add(obj)
                if ((obj == entry and section in (".text$main", ".text$run_main")) or
                        (obj == WRAPPER and section == ".text")):
                    require((obj, section) not in sections, f"duplicate startup section {obj}:{section}")
                    sections[obj, section] = (start, size)
        else:
            chunk = None
    missing = live.keys() - provider.keys() - set(WRAPS)
    require(not missing, f"missing selected provider {min(missing, default='')}")
    return provider, sections, contributing


def _relative(stream, text, site, target, callback):
    """Validate the operand in the image itself, including its instruction kind."""
    start, size, offset = text
    require(start + 3 <= site and site + 4 <= start + size, "relocation outside image text")
    stream.seek(offset + site - start - 3)
    prefix, disp = struct.unpack("<3si", stream.read(7))
    opcode = prefix == b"\x48\x8d\x0d" if callback else prefix[-1] in (0xe8, 0xe9)
    require(opcode and site + 4 + disp == target, f"substituted startup target at RVA {site:x}")


def _startup(root, exe, entry, init, live, sections, text):
    tool = _llvm("llvm-objdump")
    require(tool, "missing LLVM relocation observer")
    # IngestMain's run_main inlines _lean_main in the pinned optimized build.
    callback = ("lp_noema_NoemaShell_Telemetry_withSwitch" if exe.name == "noema-ingest.exe"
                else "_lean_main")
    expected = {
        (entry, ".text$main"): {init: init, "run_main": "run_main",
                                **{name: "__wrap_" + name for name in WRAPS}},
        (entry, ".text$run_main"): {callback: callback},
        (WRAPPER, ".text"): {AUTO: AUTO, "noema_record_main": "noema_record_main",
                              **{"__real_" + name: name for name in WRAPS}},
    }
    required = {(obj, section, sym) for (obj, section), targets in expected.items() for sym in targets}
    observations, pins = [], {}
    with exe.open("rb") as stream:
        for obj in (entry, WRAPPER):
            raw = _observe(tool, root / obj, "-r")
            pins[obj] = _sha(raw)
            section = None
            for line in raw.splitlines():
                if line.startswith(b"RELOCATION RECORDS FOR ["):
                    section = line[24:-2].decode()
                    continue
                targets = expected.get((obj, section))
                match = _RELOC.fullmatch(line) if targets else None
                if not match:
                    continue
                name = match[2].decode()
                if name not in targets:
                    continue
                target = targets[name]
                require((obj, section) in sections and target in live,
                        f"missing startup section or target {obj}:{section} {target}")
                start, size = sections[obj, section]
                offset = int(match[1], 16)
                require(offset + 4 <= size, f"relocation outside {obj}:{section}")
                _relative(stream, text, start + offset, live[target], name == "run_main")
                required.discard((obj, section, name))
                observations.append([obj, section, offset, name, target, live[target]])
    require(not required, f"missing startup relocation {min(required, default='')}")
    return dict(observerSha256=_digest(tool), relocationsSha256=pins, targets=observations)


def validate_selection(report, entry):
    """Keep post-link evidence mandatory even if the source catalog is intact."""
    name = Path(report["exe"]).name
    selection = report.get("selection")
    if name not in ROOTS and selection is None:
        return
    require(selection and ROOTS.get(name) == entry == selection.get("entryModule"),
            f"missing or wrong post-link entry for {name}")
    direct = {r["object"] for r in report["objects"] if r["direct"]}
    offered = {(j["path"], obj) for j in report["jobs"][1:] for obj in j["inputs"]}
    extracted = [(r["archive"], r["object"]) for r in selection["extracted"]]
    unused = list(map(tuple, selection["unextracted"]))
    require(selection["direct"] == sorted(direct) and set(extracted + unused) == offered and
            len(extracted + unused) == len(offered), "inconsistent input selection")
    loaded = direct | {obj for _, obj in extracted}
    providers = selection["providers"]
    source = selection.get("entryObject")
    require(source in direct and source == report["jobs"][0]["inputs"][0] and
            WRAPPER in loaded and source in providers and selection.get("startup", {}).get("targets"),
            f"missing post-link entry observation for {name}")
    for obj, symbols in providers.items():
        require(not symbols or obj in loaded, f"unextracted member claimed as provider {obj}")
    for member in report["modules"]:
        obj = member.get("selectedObject")
        candidates = {item["object"] for item in member["objectCandidates"]}
        require(obj and candidates & loaded == {obj} and
                sum(s == member["symbol"] for s, _ in providers.get(obj, [])) == 1,
                f"wrong selected object for {member['module']}")
    require([m.get("selectedObject") for m in report["modules"] if m["module"] == entry] == [source],
            f"unobserved entry initializer for {entry}")


def select_providers(root, exe, report, definitions, raw):
    """Add selection only after binding every local public symbol and startup edge."""
    module = ROOTS.get(exe.name)
    require(module, f"unrecognized deployment image {exe.name}")
    args = report["externalArguments"]
    flag = "-Wl,--Map=.lake/build/bin/" + exe.name + ".map"
    require([a for a in args if a.startswith("-Wl,--Map")] == [flag] and
            args.count("-Wl,--verbose") == 1 and args.count("-fuse-ld=lld") == 1 and
            sorted(a for a in args if a.startswith("-Wl,--wrap")) ==
            sorted("-Wl,--wrap=" + name for name in WRAPS), f"missing link observations for {exe.name}")
    trace = json.loads(_sidecar(root, exe, ".trace"))
    require([k for k, _ in trace["inputs"] if k.endswith(":linkInfo")] == [module + ":linkInfo"],
            f"wrong deployment root for {exe.name}")
    members, extracted, discarded = _loads(report, definitions, trace.get("log", []))
    direct = {item["object"] for item in report["objects"] if item["direct"]}
    entry = report["jobs"][0]["inputs"][0]
    require(entry in direct and entry.startswith("ir/" + module.replace(".", "/") + ".c.o")
            and WRAPPER in members.values(), f"unselected deployment entry or wrapper for {module}")
    base, text = _pe(exe)
    live, external = _live(raw, base, definitions)
    path = Path(str(exe) + ".map")
    require(path.is_file() and path.resolve() == path, "missing or redirected link map")
    with path.open("rb") as stream:
        provider, sections, contributing = _mapped(stream, direct, members, definitions, live, entry)
    init = "initialize_noema_" + module.replace(".", "_")
    require(all(provider.get(s) == entry for s in ("main", "run_main", init)) and
            all(provider.get("__wrap_" + s) == WRAPPER for s in WRAPS) and
            provider.get("noema_invoke_main") == WRAPPER and AUTO in provider and
            provider.get("noema_record_main") == provider[AUTO] and
            not set(WRAPS).intersection(provider), f"wrong startup provider for {module}")
    startup = _startup(root, exe, entry, init, live, sections, text)
    by_object = defaultdict(list)
    for symbol, obj in sorted(provider.items()):
        by_object[obj].append([symbol, live[symbol]])
    for member in report["modules"]:
        name = member["symbol"]
        obj = provider.get(name)
        require(obj and obj in {r["object"] for r in member["objectCandidates"]},
                f"missing selected initializer {name}")
        member["selectedObject"] = obj
    for member in report["unselectedModules"]:
        require(not any(r["object"] in by_object for r in member["objectCandidates"]),
                f"live module without initializer {member['module']}")
    for item in report["objects"]:
        obj = item["object"]
        item["selectedDefinitions"] = len(by_object[obj])
        item["contributesSections"] = obj in contributing
    report["selection"] = dict(entryModule=module, entryObject=entry, mapSha256=_digest(path),
                               direct=sorted(direct), extracted=extracted, unextracted=discarded,
                               discarded=sorted((direct | set(members.values())) - contributing),
                               providers=dict(by_object), external=external, startup=startup)
    validate_selection(report, module)
    report["limitations"] = [
        "Stationary trusted Lake build, LLD diagnostics and LLVM observations assumed.",
        "Selection covers local public definitions. Static internals and external code remain open.",
        "Startup relocation checks do not establish source equivalence or runtime execution.",
    ]
