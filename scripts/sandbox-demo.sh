#!/usr/bin/env bash
# Sandbox demo: runs each probe mode directly (the operation succeeds) and through
# the sandbox launcher (the operation is denied).  Exits 0 only if every expectation holds.
set -u
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
PROBE="$WORK/probe.exe"
gcc -O2 -static -o "$PROBE" tools/probe/probe.c -lws2_32 || { echo "probe build failed"; exit 1; }
lake build noemasandboxdemo >/dev/null 2>&1 || { echo "lake build failed"; exit 1; }
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
w() { cygpath -w "$1"; }

# local TCP listener on 127.0.0.1 (python): accepts and drops connections
PORT=48765
python -I -c "
import socket,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1); s.bind(('127.0.0.1',$PORT)); s.listen(16); s.settimeout(1)
end=time.time()+180
while time.time()<end:
    try:
        c,_=s.accept(); c.close()
    except Exception:
        pass
" &
LPID=$!
SECRET="$WORK/secret.db"; echo secret > "$SECRET"
PROFILEFILE="$USERPROFILE/.noema-sandbox-demo-secret.txt"; echo secret > "$PROFILEFILE"
trap 'kill $LPID 2>/dev/null; rm -rf "$WORK"; rm -f "$PROFILEFILE"' EXIT
sleep 1
GRANTED="$WORK/granted"; OTHER="$WORK/other"; mkdir "$GRANTED" "$OTHER"
FAILS=0
printf '%-36s %-24s %-40s %s\n' CHECK DIRECT SANDBOXED RESULT
check() { # name expected_direct expected_sandbox [sandbox options...]; probe args in DIRECT_ARGS
  local name="$1" ed="$2" es="$3"; shift 3
  local direct sand ok=OK
  direct=$("$PROBE" "${DIRECT_ARGS[@]}" 2>&1 | head -1)
  sand=$("$DEMO" "$PROBE" "$@" -- "${DIRECT_ARGS[@]}" 2>&1 | head -1)
  [[ "$direct" == "$ed"* ]] || ok=FAIL
  [[ "$sand" == "$es"* ]] || ok=FAIL
  [[ $ok == OK ]] || FAILS=$((FAILS+1))
  printf '%-36s %-24s %-40s %s\n' "$name" "${direct:0:24}" "${sand:0:40}" "$ok"
}
DIRECT_ARGS=(read "$(w "$PROFILEFILE")");              check "read file in user profile" ALLOWED DENIED
DIRECT_ARGS=(read "$(w "$SECRET")");                   check "read a .db file (not granted)" ALLOWED DENIED
DIRECT_ARGS=(tcp 127.0.0.1 $PORT);                     check "tcp connect 127.0.0.1" ALLOWED DENIED
DIRECT_ARGS=(tcp 1.1.1.1 53);                          check "tcp connect external 1.1.1.1:53" ALLOWED DENIED
DIRECT_ARGS=(spawn);                                   check "spawn cmd.exe" ALLOWED DENIED
DIRECT_ARGS=(env USERPROFILE);                         check "env USERPROFILE visible" ALLOWED DENIED
DIRECT_ARGS=(env PATH);                                check "env PATH visible" ALLOWED DENIED
DIRECT_ARGS=(write "$(w "$GRANTED")");                 check "write into granted dir" ALLOWED ALLOWED --grant-w "$(w "$GRANTED")"
DIRECT_ARGS=(write "$(w "$OTHER")");                   check "write into non-granted dir" ALLOWED DENIED --grant-w "$(w "$GRANTED")"
DIRECT_ARGS=(write "$(w "$GRANTED")");                 check "write into read-only grant" ALLOWED DENIED --grant-r "$(w "$GRANTED")"
DIRECT_ARGS=(read "$(w "$GRANTED")\\probe-write.txt"); check "read file in read-only grant" ALLOWED ALLOWED --grant-r "$(w "$GRANTED")"
DIRECT_ARGS=(read "$(w "$GRANTED")\\probe-write.txt"); check "read file after grant revoked" ALLOWED DENIED

# WG-7197. Independent launchers request the same cold grant. A later launch must
# refuse a root ACE whose SID and rights still match but whose inheritance changed.
TREE="$(w "$GRANTED")"
tree_pids=()
for i in 1 2 3 4; do
  "$DEMO" "$PROBE" --grant-tree-r "$TREE" -- "${DIRECT_ARGS[@]}" >"$WORK/tree-$i" 2>&1 &
  tree_pids+=("$!")
done
ok=OK
for pid in "${tree_pids[@]}"; do wait "$pid" || ok=FAIL; done
for i in 1 2 3 4; do grep -q '^ALLOWED' "$WORK/tree-$i" || ok=FAIL; done
[[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "concurrent cold tree grant" "-" "four readers" "$ok"
check "reuse tree grant" ALLOWED ALLOWED --grant-tree-r "$TREE"
ok=FAIL
if NOEMA_TEST_TREE="$TREE" pwsh -NoProfile -Command '
  $ErrorActionPreference = "Stop"
  $acl = Get-Acl -LiteralPath $env:NOEMA_TEST_TREE
  $rules = @($acl.GetAccessRules($true, $false, [System.Security.Principal.SecurityIdentifier]) |
    Where-Object { $_.IdentityReference.Value.StartsWith("S-1-15-3-") })
  if ($rules.Count -ne 1) { throw "expected one explicit capability ACE" }
  $r = $rules[0]
  $acl.SetAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new(
    $r.IdentityReference, $r.FileSystemRights, $r.AccessControlType))
  Set-Acl -LiteralPath $env:NOEMA_TEST_TREE -AclObject $acl
'; then
  out=$("$DEMO" "$PROBE" --grant-tree-r "$TREE" -- "${DIRECT_ARGS[@]}" 2>&1)
  [[ $? == 3 && "$out" == LAUNCH-ERROR*"unexpected tree grant ACE"* ]] && ok=OK
fi
[[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "reject non-inheritable tree grant" "-" "before launch" "$ok"
out=$("$DEMO" --tree-revoke "$TREE" 2>&1 | tr -d '\r')
ok=FAIL; [[ "$out" == "REVOKED 1" ]] && ok=OK; [[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "revoke altered tree grant" "-" "$out" "$ok"

# resource limits (sandboxed only)
lim() { local name="$1" want="$2"; shift 2; local out ok=FAIL
  out=$("$DEMO" "$PROBE" "$@" 2>&1 | tail -1)
  [[ "$out" == *"$want"* ]] && ok=OK; [[ $ok == OK ]] || FAILS=$((FAILS+1))
  printf '%-36s %-24s %-40s %s\n' "$name" "-" "${out:0:40}" "$ok"; }
lim "memory limit (64 MiB, alloc 512)" "mem=true" --mem 67108864 -- alloc 512
lim "cpu limit (300 ms, spin)" "cpu=true" --cpu 300 --wall 20000 -- spin
lim "wall timeout (1 s, sleep)" "timedOut=true" --wall 1000 -- sleep
# output (WG-6742): kept whole under the cap (20 MiB, past the old 16 MiB cap), refused by name over it (300 MiB of
# the 256 MiB cap), never handed back cut short
bytes=$("$DEMO" "$PROBE" --wall 120000 -- flood 20 2>/dev/null | grep -v '^EXIT' | wc -c)
ok=FAIL; [[ "$bytes" -eq $((20 * 1024 * 1024)) ]] && ok=OK; [[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "output over 16 MiB kept whole" "-" "$bytes bytes" "$ok"
out=$("$DEMO" "$PROBE" --wall 120000 -- flood 300 2>&1 | tr -d '\r'); code=$?
ok=FAIL; [[ "$out" == LAUNCH-ERROR*"sandbox.output-limit"* && "$out" != *EXIT* && "$out" != *xxxx* ]] && ok=OK
[[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "output over the cap -> refused" "-" "${out:0:40}" "$ok"

# fail closed: a bad grant must refuse to run, and the program must not run
out=$("$DEMO" "$PROBE" --grant-w "$(w "$WORK")\\does-not-exist" -- spawn 2>&1 | head -1)
ok=FAIL; [[ "$out" == LAUNCH-ERROR*"refusing to run"* ]] && ok=OK; [[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "bad grant -> refuse to run" "-" "${out:0:40}" "$ok"

# profile names: the launcher reports the SID of a run's profile before anything runs; a fixed or malformed
# name is refused (WG-6275: no shared SID)
sid=$("$DEMO" --profile-sid noema.run.demo.1 2>&1 | head -1)
ok=FAIL; [[ "$sid" == SID\ S-1-15-2-* ]] && ok=OK; [[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "profile SID reported before launch" "-" "${sid:0:40}" "$ok"
out=$("$DEMO" "$PROBE" --profile noema.sandbox.v1 -- spawn 2>&1 | head -1)
ok=FAIL; [[ "$out" == LAUNCH-ERROR*"refusing to run"* ]] && ok=OK; [[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "fixed shared profile name -> refused" "-" "${out:0:40}" "$ok"

# the render server's events pipe opens inside the sandbox (WG-6275): render-serve.ps1 creates the pipe with the
# DACL of this run's profile SID, the sandboxed stand-in (probe pipe) opens it, the supervisor sees the connection.
# No GPU and no renderer: the stand-in only opens the pipe.
PIPERUN="$WORK/pipe-run"; mkdir -p "$PIPERUN" "$WORK/world" "$WORK/spv"
pipe_out=$(pwsh -NoProfile -File plugins/nyn/scripts/render-serve.ps1 -Run "$(w "$PIPERUN")" -Launcher "$(w "$DEMO")" \
  -Exe "$(w "$PROBE")" -World "$(w "$WORK/world")" -Spv "$(w "$WORK/spv")" -Ncam "$(w "$WORK")\\x.ncam" \
  -Scene "$(w "$WORK")\\x.scene" -NoLock -PipeProbe 2>&1 | tr -d '\r')
ok=FAIL; [[ "$pipe_out" == *"SHUTDOWN probe-connected"* && "$pipe_out" == *"EXIT 0 "* ]] && ok=OK
[[ $ok == OK ]] || FAILS=$((FAILS+1))
printf '%-36s %-24s %-40s %s\n' "events pipe opens inside sandbox" "-" "$(echo "$pipe_out" | grep -m1 SHUTDOWN)" "$ok"

if [[ $FAILS -eq 0 ]]; then echo "ALL EXPECTATIONS HOLD"; exit 0; else echo "$FAILS EXPECTATION(S) FAILED"; exit 1; fi
