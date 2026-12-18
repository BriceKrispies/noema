"""Recognize cfg-selected source items, before expansion, for one native binary.

The caller replays each syntax tree and authenticates the observed build and
native compiler probe. No candidate item list or additional cfg switches enter
the traversal. Ambiguous module ownership and unknown cfg semantics refuse.
"""
from pathlib import PurePosixPath
import re

import cargo_requirements
from inventory_store import digest, require


def _attribute(text, facts, features):
    match = re.fullmatch(r"#\s*\[\s*([A-Za-z_][A-Za-z_0-9]*)\s*(\(.*\))?\s*\]", text, re.S)
    require(match, "unsupported Rust attribute " + text)
    name, args = match.groups()
    if name == "cfg":
        require(args, "missing cfg predicate")
        return cargo_requirements._cfg("cfg" + args, facts, features=features), False
    require(name in ("repr", "link", "derive", "inline", "allow", "warn", "deny", "forbid",
                     "must_use", "cold", "non_exhaustive", "deprecated"),
            "unsupported Rust attribute or module form " + name)
    return True, name == "derive"


def select(binary, sources, trees, probe):
    """Derive the module closure from Git and compare it with dep-info in both directions."""
    manifest, query = binary["manifest"], binary["selection"]
    facts = {tuple(pair) for pair in probe["facts"]}
    require(query["manifest"] == manifest and probe["target"] == binary["configuration"]["target"]
            and probe["version"].splitlines() == binary["configuration"]["compilerVersion"]
            and sorted(query["facts"]) == sorted(probe["facts"]), "unverified native Rust cfg facts")
    raw = sources[manifest]
    _, _, declared, _ = cargo_requirements._read(manifest, raw, probe["facts"])
    projection = cargo_requirements.project(manifest, raw, probe["facts"], query["defaults"], query["requested"])
    root = binary["units"][binary["root"]]
    require(all(projection[k] == binary["configuration"][k] for k in projection)
            and sorted(root["features"]) == projection["features"]
            and sorted(root["declaredFeatures"]) == sorted(declared),
            "missing or inconsistent root feature provenance")
    features = set(declared), set(projection["features"])
    entry = binary["target"]["path"]
    pending = [(entry, ())]
    files, modules = {}, set()
    directory = PurePosixPath(entry).parent
    while pending:
        path, prefix = pending.pop()
        require(path in trees and path not in files, "unobserved or reused Rust module " + path)
        source = sources[path]
        declarations, opaque = [], []
        files[path] = dict(module=list(prefix), declarations=declarations, unexpanded=opaque)

        def text(node):
            return source[node["start"]:node["end"]].decode()

        def walk(parent, module, active, enclosing=None, module_scope=False):
            attributes = []
            for node in parent["children"]:
                kind = node["kind"]
                require(kind != "inner_attribute_item", "unsupported Rust inner attribute")
                if kind == "attribute_item":
                    attributes.append(node)
                    continue
                item = kind.endswith("_item") or kind in ("use_declaration", "extern_crate_declaration",
                                                         "associated_type")
                require(not attributes or item, "unsupported Rust attribute placement")
                enabled, child_module, owner = active, module, enclosing
                for attr in attributes:
                    condition, derive = _attribute(text(attr), facts, features)
                    enabled = enabled and condition
                    if derive:
                        opaque.append(dict(kind="derive", start=attr["start"], end=attr["end"]))
                attributes = []
                require(kind != "macro_definition", "unsupported Rust macro definition")
                if kind == "macro_invocation":
                    require(not module_scope and parent["kind"] != "declaration_list"
                            and not re.match(r"(?:.*::)?include\s*!", text(node), re.S),
                            "unsupported Rust item or include macro")
                    opaque.append(dict(kind=kind, start=node["start"], end=node["end"], active=enabled))
                    continue
                if item:
                    children = node["children"]
                    names = [text(c) for c in children if c["kind"] in ("identifier", "type_identifier")]
                    name = names[0] if names and kind not in ("impl_item", "use_declaration") else None
                    owner = node["start"]
                    row = dict(kind=kind, name=name, module=list(module), active=enabled,
                               parentStart=enclosing, start=owner, end=node["end"],
                               sha256=digest(source[owner:node["end"]]))
                    declarations.append(row)
                    if kind == "mod_item":
                        require(module_scope and len(names) == 1 and re.fullmatch(r"[A-Za-z_]\w*", name),
                                "unsupported Rust module form")
                        child_module = module + (name,)
                        inline = any(c["kind"] == "declaration_list" for c in children)
                        row["inline"] = inline
                        if enabled:
                            require(child_module not in modules, "duplicate active Rust module " + name)
                            modules.add(child_module)
                            if not inline:
                                base = directory.joinpath(*child_module)
                                choices = [p for p in (str(base) + ".rs", str(base / "mod.rs")) if p in sources]
                                require(len(choices) == 1, "absent or ambiguous Rust module " + name)
                                row["source"] = choices[0]
                                pending.append((choices[0], child_module))
                scope = (kind == "declaration_list" and parent["kind"] == "mod_item"
                         or kind == "expression_statement" and module_scope)
                walk(node, child_module, enabled, owner, scope)
            require(not attributes, "dangling Rust attribute")

        walk(trees[path], prefix, True, module_scope=True)
    observed = {s["path"] for s in binary["sources"]}
    require(len(observed) == len(binary["sources"]) and observed == files.keys(),
            "Rust module closure differs from production dep-info")
    return files
