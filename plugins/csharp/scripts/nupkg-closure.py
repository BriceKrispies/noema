#!/usr/bin/env python3
"""Copy the .nupkg closure of some NuGet packages from a global packages folder into a flat feed folder.

Usage: python -I nupkg-closure.py GLOBAL_PACKAGES_DIR FEED_DIR ID/VERSION [ID/VERSION ...]

Walks the <dependency> entries of every group in each nuspec (all target frameworks, so the closure is an
over-approximation), taking the lowest version that satisfies the dependency's lower bound among the versions
present in the folder. Reads only; writes the nupkg files into FEED_DIR. Prints each copied file and any
dependency the folder does not hold (those are reported, never guessed).
"""
import os, re, shutil, sys, zipfile
import xml.etree.ElementTree as ET

def vkey(v):
    core = v.split('-')[0].split('+')[0]
    return tuple(int(p) if p.isdigit() else 0 for p in core.split('.'))

def versions(root, pid):
    d = os.path.join(root, pid.lower())
    if not os.path.isdir(d):
        return []
    return sorted([v for v in os.listdir(d) if os.path.isfile(os.path.join(d, v, f"{pid.lower()}.{v}.nupkg"))], key=vkey)

def lower_bound(rng):
    m = re.match(r"^[\[(]\s*([^,\])]+)", rng)
    return m.group(1).strip() if m else rng.strip()

def main():
    root, feed, roots = sys.argv[1], sys.argv[2], sys.argv[3:]
    os.makedirs(feed, exist_ok=True)
    seen, missing, todo = set(), [], []
    for r in roots:
        pid, ver = r.split('/')
        todo.append((pid, ver))
    while todo:
        pid, ver = todo.pop()
        key = (pid.lower(), ver)
        if key in seen:
            continue
        seen.add(key)
        path = os.path.join(root, pid.lower(), ver, f"{pid.lower()}.{ver}.nupkg")
        if not os.path.isfile(path):
            missing.append(f"{pid}/{ver}")
            continue
        dst = os.path.join(feed, os.path.basename(path))
        if not os.path.isfile(dst):
            shutil.copyfile(path, dst)
            print("copied", pid, ver)
        with zipfile.ZipFile(path) as z:
            nuspec = [n for n in z.namelist() if n.endswith('.nuspec') and '/' not in n][0]
            xml = z.read(nuspec)
        # the namespace from the parsed root: some nuspecs are UTF-16
        spec = ET.fromstring(xml)
        ns = spec.tag[1:].split('}')[0] if spec.tag.startswith('{') else ''
        for dep in spec.iter('{%s}dependency' % ns if ns else 'dependency'):
            did, rng = dep.get('id'), dep.get('version') or '0'
            lb = lower_bound(rng)
            cands = [v for v in versions(root, did) if vkey(v) >= vkey(lb)]
            if cands:
                todo.append((did, cands[0]))
            else:
                missing.append(f"{did} >= {lb} (needed by {pid}/{ver})")
    print("missing:", *sorted(set(missing)), sep="\n  ") if missing else print("no missing dependencies")

main()
