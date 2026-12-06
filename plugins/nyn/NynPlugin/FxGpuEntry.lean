import NynPlugin.FxBatch
/-!
# `NynPlugin.FxGpuEntry`: the graphics-submission selector of the executor's entry (WG-6398)

`fx.run` (`NynPlugin.FxBatch`) is the program's one entry.  The graphics-submission handlers are Noema
definitions ingested from `NynPlugin.FxGpuSubmit` (names `lean.NynPlugin.FxGpu.Sub.*`); this module adds the
selector that reaches them and the conversions between the entry's bytes and the arrays those definitions
read and write:

* selector 16: `kind` is the operation code, the payload is the step function's input (96 request bytes,
  64 bytes of handle words, then the log), the answer is the next action
  (`NynPlugin.FxGpu.Sub.submit`).

A device or render part that is also Noema-defined adds its own selector the same way: `gpuSelectors` takes
the rest of the chain.
-/
namespace NynPlugin.Fx

open Noema Noema.Authority

def intArr : Ty := .array .int

/-- Bytes of an array of ints (`toBytes 0 (zeros n)`), each element below 256. -/
def toBytesFn : NExpr :=
  .fn "put" "k" .int [] (fnTy [.bytes] [] .bytes)
    (.fn "put_" "acc" .bytes [] .bytes
      (ite (ge (v "k") (.prim (.arrLen .int) [v "outA"])) (v "acc")
        (app2 (v "put") (add (v "k") (i 1)) (setU8 (v "acc") (v "k") (.prim (.arrGet .int) [v "outA", v "k"])))))

def submitRef : NExpr := .ref "lean.NynPlugin.FxGpu.Sub.submit" []

/-- The bytes of the payload as one int per byte. -/
def inBytesFn : NExpr :=
  .fn "cp" "k" .int [] (fnTy [intArr] [] intArr)
    (.fn "cp_" "acc" intArr [] intArr
      (ite (ge (v "k") (blen (v "p"))) (v "acc")
        (app2 (v "cp") (add (v "k") (i 1)) (.prim (.arrPush .int) [v "acc", byteAt (v "p") (v "k")]))))

/-- The graphics-submission selector (16), then `rest`. -/
def gpuSelectors (rest : NExpr) : NExpr :=
  ite (eq (v "sel") (i 16))
    (let_ "inArr" (app2 inBytesFn (i 0) (.prim (.arrEmpty .int) []))
    (let_ "outA" (app2 submitRef (v "kind") (v "inArr"))
      (app2 toBytesFn (i 0) (zeros (.prim (.arrLen .int) [v "outA"])))))
    rest

/-- `fx.run` with the graphics-submission selector. -/
def runDefGpu : DefId × Ty × NExpr :=
  ("fx.run", fnTy [.int, .int, .u64, .bytes, .int, .int] fxEffs .bytes,
   lamsE [("sel", .int), ("kind", .int), ("ident", .u64), ("p", .bytes), ("rc", .int), ("rb", .int)]
     fxEffs .bytes
     (let_ "n" (blen (v "p"))
       (ite (eq (v "sel") (i 0)) fileBody
       (ite (eq (v "sel") (i 1)) writeBody
       (ite (eq (v "sel") (i 2)) deliverBody
         (coreSelectors (gpuSelectors (.fail .bytes "fx.run: unknown selector"))))))))

/-- Every definition of the executor with the graphics-submission selector. -/
def defsGpu : List (DefId × Ty × NExpr) := [utf8Def, runDefGpu]

end NynPlugin.Fx
