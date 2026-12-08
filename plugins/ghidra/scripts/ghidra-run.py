"""Write the JSON-RPC lines for the Ghidra tools of WG-6578 (run with `python -I`).

    ghidra-run.py javac OUT.jsonl                     compile the patched java.io.WinNTFileSystem
    ghidra-run.py export OUT.jsonl EXE PATCH_SHA256   export EXE with Ghidra, the patched class as input
    ghidra-run.py blob ANSWER.out                     print the sha256 of the output blobs of the last answer

The first lines are the tool objects (out/toolchain/ghidra-tools.jsonl); the last is one `tool.run`.  Binaries and the
compiled class travel as stored blobs under $GHIDRA_RUNROOT/out/tools/blobs (a directory with no dot-prefixed path
element: Ghidra refuses a project path that has one).  The patch edits one line of the JDK's own source, read from
the JDK's src.zip (the verified download): `getNameMax` returns 255 (NTFS) instead of asking GetVolumeInformation,
which the AppContainer is denied on the volume root.
"""
import hashlib, json, os, sys, zipfile

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
runroot = os.environ.get("GHIDRA_RUNROOT", "")
dl = os.path.join(os.environ.get("LOCALAPPDATA", ""), "Noema", "downloads")


def tools_head():
    with open(os.path.join(root, "out", "toolchain", "ghidra-tools.jsonl"), encoding="utf-8") as f:
        return f.read()


def grant(tool):
    return [{"kind": "host.tool.run", "scope": {"path": "tool." + tool}}]


def put_blob(data):
    sha = hashlib.sha256(data).hexdigest()
    blobs = os.path.join(runroot, "out", "tools", "blobs")
    os.makedirs(blobs, exist_ok=True)
    p = os.path.join(blobs, sha)
    if not os.path.exists(p):
        with open(p, "wb") as f:
            f.write(data)
    return sha


def jdk_source(name):
    z = zipfile.ZipFile(os.path.join(dl, "temurin-25.0.5.1-extracted", "jdk-25.0.5.1+2", "lib", "src.zip"))
    return z.read("java.base/" + name).decode("utf-8")


NL = "\n"
BS = chr(92)  # a backslash


def patched_sources():
    """The two edited JDK sources.  1: File.createTempFile asks the file name limit of the volume with
    GetVolumeInformation on the volume root, which the AppContainer is denied; answer 255 (NTFS).  2: Path.toRealPath
    lists every ancestor directory with FindFirstFile, which is denied on C:/Users; on access denied keep the name as
    given (no case normalisation, no link resolution)."""
    a = jdk_source("java/io/WinNTFileSystem.java")
    old = "        return getNameMax0(getPathForWin32Calls(s));" + NL
    assert a.count(old) == 1, "the JDK source is not the one the patch was written for"
    a = a.replace(old, "        return 255; // Noema patch (WG-6578): the AppContainer is denied GetVolumeInformation on the volume root" + NL)
    b = jdk_source("sun/nio/fs/WindowsLinkSupport.java")
    old = ("            } catch (WindowsException e) {" + NL + "                e.rethrowAsIOException(path);" + NL +
           "            }" + NL + "            curr = end + 1;" + NL)
    assert b.count(old) == 1, "the JDK source is not the one the patch was written for"
    new = NL.join([
        "            } catch (WindowsException e) {",
        "                // Noema patch (WG-6578): the AppContainer may not list an ancestor directory",
        "                if (e.lastError() != 5) e.rethrowAsIOException(path);",
        "                sb.append(path.substring(curr, end));",
        "                if (next != -1) sb.append('" + BS + BS + "');",
        "            }",
        "            curr = end + 1;", ""])
    return a, b.replace(old, new)


def rpc_line(req):
    return json.dumps(req) + "\n"


mode = sys.argv[1]
if mode == "blob":
    r = json.loads(open(sys.argv[2]).read().splitlines()[-1])["result"]
    print(" ".join(o["sha256"] for o in r["outputs"]))
elif mode == "javac":
    sa, sb = patched_sources()
    req = {"jsonrpc": "2.0", "id": 2, "method": "tool.run",
           "params": {"tool": "tool.ghidra-javac",
                      "values": ["classes/java/io/WinNTFileSystem.class", "classes/sun/nio/fs/WindowsLinkSupport.class",
                                 "in/jdksrc/java/io/WinNTFileSystem.java", "in/jdksrc/sun/nio/fs/WindowsLinkSupport.java"],
                      "inputs": {"in/jdksrc/java/io/WinNTFileSystem.java": sa,
                                 "in/jdksrc/sun/nio/fs/WindowsLinkSupport.java": sb},
                      "grants": grant("ghidra-javac")}}
    with open(sys.argv[2], "w", encoding="utf-8", newline=chr(10)) as f:
        f.write(tools_head() + rpc_line(req))
elif mode == "export":
    out, exe, patch = sys.argv[2], sys.argv[3], sys.argv[4]
    sha = put_blob(open(exe, "rb").read())
    exp = os.path.join(root, "plugins", "ghidra", "export")
    inputs = {"in/scripts/" + n: open(os.path.join(exp, n), encoding="utf-8").read()
              for n in ("NoemaOptions.java", "NoemaExport.java")}
    inputs["in/" + os.path.basename(exe)] = {"blob": sha}
    p1, p2 = patch.split(",")
    inputs["in/jdkpatch/java/io/WinNTFileSystem.class"] = {"blob": p1}
    inputs["in/jdkpatch/sun/nio/fs/WindowsLinkSupport.class"] = {"blob": p2}
    req = {"jsonrpc": "2.0", "id": 2, "method": "tool.run",
           "params": {"tool": "tool.ghidra-export",
                      "values": ["proj", "in/" + os.path.basename(exe), "in/scripts/NoemaOptions.java", "in/scripts/NoemaOptions.java",
                                 "in/scripts/NoemaExport.java", "out/export.gpx"],
                      "inputs": inputs, "grants": grant("ghidra-export")}}
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(tools_head() + rpc_line(req))
    print("exe blob", sha)
