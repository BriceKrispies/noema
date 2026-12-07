import NoemaShell.Shell
open Noema Noema.Json Noema.Api NoemaShell

/-- A request committing `n` value objects of about `size` bytes each, through the JSON-RPC path. -/
def main (args : List String) : IO UInt32 := do
  let n := (args[0]?.bind String.toNat?).getD 20
  let size := (args[1]?.bind String.toNat?).getD 100000
  let objs : List (ObjId × SemObject) := (List.range n).map fun i =>
    let bytes := ByteArray.mk ((Array.range size).map fun j => UInt8.ofNat ((j * 31 + i * 7 + j / 251) % 256))
    (s!"v{i}", .value ⟨.bytes, .lit (.bytes bytes)⟩)
  let t0 ← IO.monoMsNow
  let ops := objs.map fun (id, o) => J.obj [("put", .arr [.str id, Api.encObject o])]
  let params := J.obj [("message", .str "bench"), ("ops", .arr ops)]
  let line := (J.obj [("jsonrpc", .str "2.0"), ("id", .num 1), ("method", .str "txn.commit"), ("params", params)]).render
  let t1 ← IO.monoMsNow
  IO.println s!"client: build and render the request ({line.utf8ByteSize} bytes) {t1 - t0} ms"
  let (st, resp) ← Rpc.step {} Server.init line
  let t2 ← IO.monoMsNow
  IO.println s!"server: Rpc.step (parse, decode, commit, render) {t2 - t1} ms; response {resp.utf8ByteSize} bytes: {String.ofList (resp.toList.take 200)}"
  IO.println s!"revisions {st.api.store.revs.length}"
  let t3 ← IO.monoMsNow
  let again ← IO.mkRef 0
  let (_, resp2) ← Rpc.step {} st line
  let t4 ← IO.monoMsNow
  again.set resp2.length
  IO.println s!"server: same request again (all objects exist) {t4 - t3} ms"
  pure 0
