/-!
# The telemetry record schema (WG-6771)

One row per record kind of the trace file written by `ffi/noema_telemetry.c` (and by the other writers of the same
schema).  `docs/telemetry.md` shows this table between generated markers; `noema-docs` checks that every record kind
the C writer emits (`"k":"..."`) is a row here and that no row names a kind the writer lacks.
-/
namespace NoemaShell.TelSchema

/-- The schema version of the trace file. -/
def version : Nat := 1

/-- A record kind: its `k` value (empty: the header line), its fields, its meaning. -/
structure Rec where
  kind : String
  name : String
  fields : String
  meaning : String

def records : List Rec := [
  ⟨"", "header", "`{\"schema\":\"noema-telemetry\",\"version\":1,\"unit\":\"ns\",\"clock\":\"QueryPerformanceCounter\",\"pid\":PID}` and, since WG-6711, `\"epoch_ns\":E`, `\"run\":ID`, `\"process\":NAME`", "the first line: the clock, the process, the wall clock (Unix ns) at `t` = 0, the run id, the program (non-Lean writers)"⟩,
  ⟨"b", "span begin", "`{\"k\":\"b\",\"id\":ID,\"p\":PARENT,\"n\":NAME,\"t\":T,\"tid\":TID}`", "a span opened on thread `tid`; `p` is the id of the enclosing span on the same thread, `0` at top level"⟩,
  ⟨"e", "span end", "`{\"k\":\"e\",\"id\":ID,\"t\":T,\"tid\":TID}`", "the span `id` closed"⟩,
  ⟨"c", "counter", "`{\"k\":\"c\",\"n\":NAME,\"v\":VALUE,\"t\":T,\"tid\":TID}`", "a counter event adding `v` to `NAME`"⟩,
  ⟨"stack", "runtime stack", "`{\"k\":\"stack\",\"n\":KIND,\"tid\":TID,\"t\":T,\"frames\":[FRAME,...]}`", "leaf first. A frame is a symbol label or an executable RVA. For allocation samples v is estimated bytes."⟩,
  ⟨"sample", "native sample", "`{\"k\":\"sample\",\"rva\":RVA,\"tid\":TID,\"t\":T}`", "the observed thread's function start relative to the executable, 0 outside it or 1 for an unknown start"⟩,
  ⟨"symbol", "native symbol", "`{\"k\":\"symbol\",\"rva\":RVA,\"n\":NAME}`", "the executable's name for an observed function start, resolved when recording ends"⟩,
  ⟨"drop", "drop", "`{\"k\":\"drop\",\"tid\":TID,\"n\":COUNT}`", "`COUNT` records of thread `TID` were dropped (`tid` 0: threads that found no ring slot)"⟩,
  ⟨"a", "attribute", "`{\"k\":\"a\",\"id\":ID,\"n\":KEY,\"s\":STR}` or `{\"k\":\"a\",\"id\":ID,\"n\":KEY,\"v\":N}`", "a string or number attached to the span `id` (a file path, a node count, memory at a stage's begin and end)"⟩,
  ⟨"g", "gauge", "`{\"k\":\"g\",\"n\":NAME,\"v\":VALUE,\"t\":T}`", "the value of `NAME` at `t` (not a sum): `proc.ws_bytes`, `proc.private_bytes`, `proc.cpu_ns`, `proc.peak_ws_bytes`, `proc.peak_private_bytes`; Node adds `node.heap_used_bytes`, `node.heap_total_bytes`, `node.external_bytes`, `node.array_buffers_bytes`"⟩]

end NoemaShell.TelSchema
