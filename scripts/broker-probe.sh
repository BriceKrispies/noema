#!/usr/bin/env bash
# The OS-level probe of the broker (WG-6429).  Builds the probe program (examples/broker/probe_os.c: it
# calls the operating system directly, never the command gate) in two variants with the pinned MinGW gcc:
#   control   the runtime with a stub in place of the broker: the probe runs unsandboxed
#   broker    the runtime with the broker (`codegen/runtime/noema_broker.c`), as every C-backend executable has it
# and runs them: the control to show every attempt would succeed, the broker variant with no switches and
# with `--allow-read` / `--allow-write` to show what the OS alone refuses.  Not a test suite: it prints the
# verdict lines.  Every run is under `timeout`; the broker's own Job Object limits the worker's memory to 8 GiB.
#
#   scripts/broker-probe.sh [OUTDIR]      (default out/broker)
set -u
cd "$(dirname "$0")/.." || exit 2
OUT="${1:-out/broker}"
GCC="${NOEMA_PINNED_GCC:-C:/ProgramData/mingw64/mingw64/bin/gcc.exe}"
FLAGS="-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -fno-use-linker-plugin -Wl,--no-insert-timestamp"
RT=codegen/runtime
mkdir -p "$OUT"
WW="$(pwd -W)"
build() { # name, middle text files...
  name="$1"; shift
  { echo '#include <winsock2.h>'; echo '#include <ws2tcpip.h>'
    for f in "$@"; do cat "$f"; echo; done; } > "$OUT/$name.c"
  "$GCC" $FLAGS ${BUILD_FLAGS:-} -I examples/broker "$OUT/$name.c" -o "$OUT/$name.exe" -Wl,-Map,"$OUT/$name.map" -luser32 -lgdi32 -lws2_32 -luserenv -ladvapi32 2> "$OUT/$name.gcc.log" \
    || { echo "FAIL build $name (see $OUT/$name.gcc.log)"; exit 1; }
}
echo 'int nbk_enter(int a, char **v, void (*p)(void), int *c) { (void)a; (void)v; (void)p; (void)c; return 0; }' > "$OUT/stub_broker.c"
RTALL="$RT/noema_rt.c $RT/noema_win.c $RT/noema_fx_file.c"
build probe-control $RTALL "$OUT/stub_broker.c" examples/broker/probe_os.c
build probe-broker $RTALL "$RT/noema_appc.c" "$RT/noema_broker.c" examples/broker/probe_os.c
# the harness: its own main and its own answers for the runtime's side of the broker (NOEMA_RT_C: no weak defaults),
# the broker's launch with an admitted --allow-net and/or a windowed run
BUILD_FLAGS=-DNOEMA_RT_C=1 build probe-harness "$RT/noema_appc.c" "$RT/noema_broker.c" examples/broker/probe_harness.c

# the valley-style link: the effects part (runtime, executor, glue) and the host program are separate objects, the
# entry object holds the broker and `__wrap_main` (`-Wl,--wrap=main`), as `noemanynbuild` links the valley
{ echo '#define NRT_LIBRARY 1'; for f in $RTALL examples/broker/entry_glue.c examples/broker/ok_program.c; do cat "$f"; echo; done; } > "$OUT/nyn_effects.c"
{ cat "$RT/noema_appc.c"; echo; cat "$RT/noema_broker.c"; echo; cat "$RT/noema_entry.c"; } > "$OUT/noema_entry.c"
for o in nyn_effects noema_entry; do
  "$GCC" -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -c "$OUT/$o.c" -o "$OUT/$o.o" || { echo "FAIL compile $o"; exit 1; }
done
"$GCC" -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w -c examples/broker/entry_main.c -o "$OUT/unit.o" || exit 1
"$GCC" -fno-use-linker-plugin -Wl,--no-insert-timestamp -Wl,--wrap=main "$OUT/unit.o" "$OUT/nyn_effects.o" "$OUT/noema_entry.o" -o "$OUT/valley-style.exe"   -Wl,-Map,"$OUT/valley-style.map" -luser32 -lgdi32 -luserenv -ladvapi32 || { echo "FAIL link valley-style"; exit 1; }
# the same link without an effects part that has a runtime: the entry object's weak defaults apply
"$GCC" -fno-use-linker-plugin -Wl,--no-insert-timestamp -Wl,--wrap=main "$OUT/unit.o" "$OUT/noema_entry.o" -o "$OUT/valley-noruntime.exe"   -Wl,-Map,"$OUT/valley-noruntime.map" -luserenv -ladvapi32 || { echo "FAIL link valley-noruntime"; exit 1; }

# the data of the probe: a file outside every grant, a directory outside every grant, one directory to grant
W="$WW/$OUT/world"
rm -rf "$OUT/world"
mkdir -p "$OUT/world/outside" "$OUT/world/allowed"
echo secret > "$OUT/world/outside/secret.txt"
echo allowed > "$OUT/world/allowed/in.txt"
export PROBE_OUTSIDE_FILE="$W/outside/secret.txt" PROBE_OUTSIDE_DIR="$W/outside" PROBE_IN_DIR="$W/allowed"

# a loopback listener in another process (python, outside any sandbox): it accepts for a minute
PORT=$(python -c "import socket;s=socket.socket();s.bind(('127.0.0.1',0));print(s.getsockname()[1]);s.close()")
python -c "
import socket,sys,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1',$PORT)); s.listen(16); s.settimeout(1)
t=time.time()
while time.time()-t<90:
    try: c,_=s.accept(); c.close()
    except Exception: pass
" &
LISTENER=$!
trap 'kill $LISTENER 2>/dev/null' EXIT
export PROBE_NET_PORT=$PORT
sleep 1

run() { # label, exe, args...
  label="$1"; exe="$2"; shift 2
  echo "== $label"
  timeout 120 "$exe" "$@" > "$OUT/run.out" 2> "$OUT/run.err"; code=$?
  grep -E '^[a-z-]+: ' "$OUT/run.out"
  sed 's/^/   stderr: /' "$OUT/run.err" | head -5
  echo "   exit $code"
  rm -f "$OUT/world/outside/probe-created.txt" "$OUT/world/allowed/new.txt"
}
run "control (no broker, no sandbox)" "$OUT/probe-control.exe"
run "broker, no switches" "$OUT/probe-broker.exe"
run "broker, --allow-read allowed" "$OUT/probe-broker.exe" --allow-read "$W/allowed"
run "broker, --allow-write allowed" "$OUT/probe-broker.exe" --allow-write "$W/allowed"
run "broker, --allow-net (the C backend admits no network)" "$OUT/probe-broker.exe" --allow-net example.org:80
PROBE_CRASH=1 run "broker, the worker crashes" "$OUT/probe-broker.exe"
PROBE_ALLOC=9 run "broker, the worker asks for 9 GiB (limit 8 GiB)" "$OUT/probe-broker.exe"

run "harness: nothing admitted, not windowed" "$OUT/probe-harness.exe"
HARNESS_WINDOWED=1 run "harness: windowed run" "$OUT/probe-harness.exe"
HARNESS_NET=1 run "harness: --allow-net admitted (internetClient capability)" "$OUT/probe-harness.exe"

echo "== valley-style link: stdin, stderr, arguments and the exit code cross the broker"
printf 'one
two
' | timeout 120 "$OUT/valley-style.exe" 7 --allow-read "$W/allowed" "a b" > "$OUT/run.out" 2> "$OUT/run.err"; code=$?
cat "$OUT/run.out"; sed 's/^/   stderr: /' "$OUT/run.err"; echo "   exit $code (the program returns 7)"
timeout 120 "$OUT/valley-style.exe" 0xC0000374 < /dev/null > /dev/null 2>&1; code=$?
echo "   exit code with the high bit set (0xC0000374, as bash shows it): $code"

echo "== link without a Noema runtime: sandboxed with nothing granted; an access switch cannot be admitted"
printf 'x
' | timeout 120 "$OUT/valley-noruntime.exe" 3 > "$OUT/run.out" 2> "$OUT/run.err"; echo "   exit $? (the program returns 3)"; cat "$OUT/run.out"
printf 'x
' | timeout 120 "$OUT/valley-noruntime.exe" 3 --allow-read "$W/allowed" > "$OUT/run.out" 2> "$OUT/run.err"; echo "   with --allow-read: exit $?"; sed 's/^/   stderr: /' "$OUT/run.err" | head -3

# already inside an AppContainer (the launcher of the tests and of the render harness): the broker runs the program
# directly.  The launcher grants read of "allowed" here, so the OS-level result is the launcher's, not the broker's.
DEMO=".lake/build/bin/noema-sandbox-demo.exe"
if [ -x "$DEMO" ]; then
  echo "== nested: probe-broker.exe inside noema-sandbox-demo (grant-r allowed), with --allow-read allowed"
  timeout 300 "$DEMO" "$WW/$OUT/probe-broker.exe" --grant-r "$W/allowed" --env "PROBE_IN_DIR=$W/allowed" --env "PROBE_OUTSIDE_FILE=$PROBE_OUTSIDE_FILE" --env "PROBE_OUTSIDE_DIR=$PROBE_OUTSIDE_DIR" --mem 8000000000 --cpu 600000 --wall 600000 -- --allow-read "$W/allowed" > "$OUT/run.out" 2> "$OUT/run.err"
  echo "   launcher exit $?"
  grep -E '^[a-z-]+: |^EXIT' "$OUT/run.out"; sed 's/^/   stderr: /' "$OUT/run.err" | head -5
fi
