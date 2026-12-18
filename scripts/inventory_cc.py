"""Record GCC inputs for a trusted Lake build. No project imports required.

The scan runs before Lake checks its cache. On a miss, compare the production
depfile with a fresh scan and check that the input fingerprint did not change.
The checker replays only the scan, with its own trusted sources and recipe.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()


def dependencies(raw):
    """Decode a single GCC -MT native make rule, including Windows drives.
    Backslashes before ordinary letters are path separators, not escapes.
    """
    line = re.sub(r"\\\r?\n", " ", raw.decode("utf-8")).rstrip("\r\n")
    if not line.startswith("native: ") or "\n" in line or "\r" in line or "\0" in line:
        raise ValueError("invalid GCC dependency rule")
    words, word = [], []
    for token in re.findall(r"\\[ \t#]|\$\$|.", line[8:] + " "):
        if token in (" ", "\t"):
            if word:
                words.append("".join(word))
                word = []
        elif token in ("#", "$"):
            raise ValueError("unexpected make syntax in GCC dependency rule")
        else:
            word.append(token[-1])
    if not words or word:
        raise ValueError("incomplete GCC dependency rule")
    return words


def identity(path):
    return dict(path=str(path), sha256=sha(path.read_bytes()))


def environment(compiler):
    """Use the same explicit environment for GCC, its probes and replay.

    In particular, never inherit search overrides or output redirections
    from Lake, a developer shell or the inventory process.
    """
    env = {"PATH": str(compiler.parent), "LC_ALL": "C"}
    if os.name == "nt":
        env.update(SYSTEMROOT=os.environ["SYSTEMROOT"], WINDIR=os.environ["SYSTEMROOT"],
                   TEMP=tempfile.gettempdir(), TMP=tempfile.gettempdir())
    return env


def program(compiler, name, cwd, env):
    value = subprocess.check_output([compiler, "-print-prog-name=" + name],
                                    cwd=cwd, env=env).decode().strip()
    path = Path(value) if Path(value).is_absolute() else Path(shutil.which(value, path=env["PATH"]))
    return identity(path.resolve(strict=True))


def invocation(compiler, output, source, flags):
    return [str(compiler), "-c", "-o", str(output), str(source), *flags,
            "-MD", "-MF", str(output) + ".d", "-MT", "native"]


def observe(compiler, output, source, flags, *, cwd=None):
    cwd = Path.cwd() if cwd is None else cwd
    env = environment(compiler)
    with tempfile.TemporaryDirectory() as tmp:
        dep = Path(tmp) / "inputs.d"
        macros = subprocess.check_output([compiler, "-E", "-dM", source, *flags,
                                          "-MD", "-MF", dep, "-MT", "native"], cwd=cwd, env=env)
        depfile = dep.read_bytes()
    inputs = []
    for label in dependencies(depfile):
        path = Path(label)
        if not path.is_absolute() or path.resolve(strict=True) != Path(os.path.abspath(path)):
            raise ValueError(f"relative or redirected GCC input {label}")
        inputs.append(identity(path.resolve(strict=True)))
    # GCC can repeat a header (for example MinGW's packing pragmas). Keep
    # every occurrence for comparison with the production depfile.
    paths = [Path(i["path"]) for i in inputs]
    if paths[0] != source or paths.count(source) != 1:
        raise ValueError("missing or duplicate primary GCC source")
    record = dict(compiler=identity(compiler), cwd=str(cwd), inputs=inputs,
                  programs={name: program(compiler, name, cwd, env) for name in ("cc1", "as")},
                  argv=invocation(compiler, output, source, flags),
                  environment={key: sha(encode(value)) for key, value in env.items()},
                  target=subprocess.check_output([compiler, "-dumpmachine"], cwd=cwd, env=env).decode().strip(),
                  recorderSha256=sha(Path(__file__).read_bytes()), python=identity(Path(sys.executable).resolve()),
                  depfileSha256=sha(depfile), macroSha256=sha(macros))
    return record, macros


def main():
    mode, obj, src, *flags = sys.argv[1:]
    output, source = Path(obj), Path(src)
    compiler = Path(shutil.which("gcc")).resolve(strict=True)
    if mode == "--scan":
        record, _ = observe(compiler, output, source, flags)
        print(sha(encode(record)))
        return
    if not re.fullmatch("[a-f0-9]{64}", mode):
        raise ValueError("expected the scan fingerprint")
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(invocation(compiler, output, source, flags), check=True, env=environment(compiler))
    record, macros = observe(compiler, output, source, flags)
    if sha(encode(record)) != mode or sha(Path(obj + ".d").read_bytes()) != record["depfileSha256"]:
        raise ValueError(f"native inputs changed during compilation of {src}")
    Path(obj + ".macros").write_bytes(macros)
    Path(obj + ".native.json").write_bytes(encode(dict(observation=record, objectSha256=sha(output.read_bytes()))))


if __name__ == "__main__":
    main()
