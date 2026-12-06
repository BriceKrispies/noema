import NynPlugin.FxFile
/-!
# nyn's executor core as Noema definitions (WG-6308, milestone F2)

`executors/effect/nyn_effects.c` judges every batch before it performs anything: eleven rules over
every request (the defect that ends the process is the first rule that fails, request by request),
the preparation of one answer per request, the admission of the whole batch (an active request without
a handler refuses the batch), and, for the test operations 74 to 81, the handlers themselves.  The
decisions of all of that are the definitions here.  The glue (`plugins/nyn/runtime/noema_fx_nyn.c`)
keeps what is inherently C: the caller's memory, the call of a registered handler (the one privileged
call, "the line": `active == 1 && mode == EXECUTE`), the standard-output line a test handler prints,
and the process trap.

Selectors of `fx.run` added here (the payload layouts are the comments of the definitions):

* 3 `plan`: inspect, prepare and admit a batch; the answer is a status byte, the defect and the
  request it was found in, and the prepared results;
* 4 `test`: a test operation's handler: the prepared result, changed;
* 5 the shape row of an operation, 6 an arena schema's ten u16.
-/
namespace NynPlugin.Fx

open Noema Noema.Authority

/-- The shape columns of the operations table, by code: request words, request arena-word mask,
request handle-word mask, result words, result arena words, result handle words, request arena
schema, result schema (`nyn_effects_operation_shape`, `nyn_effects_operation_result_schema`).  Codes
74 to 81 are the test operations. -/
def opRows : List (List Nat) :=
  [[0, 0, 0, 0, 0, 0, 0, 0],
   [6, 0, 32, 6, 0, 0, 0, 0],
   [8, 0, 49, 5, 0, 0, 0, 0],
   [6, 0, 1, 6, 0, 0, 0, 0],
   [8, 0, 35, 8, 0, 0, 0, 0],
   [7, 0, 19, 8, 0, 0, 0, 0],
   [8, 0, 39, 5, 0, 0, 0, 0],
   [8, 0, 39, 5, 0, 0, 0, 0],
   [7, 0, 19, 5, 0, 0, 0, 0],
   [6, 0, 15, 5, 0, 0, 0, 0],
   [5, 0, 3, 5, 0, 0, 0, 0],
   [8, 0, 7, 5, 0, 0, 0, 0],
   [8, 0, 7, 5, 0, 0, 0, 0],
   [8, 0, 15, 5, 0, 0, 0, 0],
   [4, 0, 3, 5, 0, 0, 0, 0],
   [6, 0, 11, 5, 0, 0, 0, 0],
   [6, 0, 15, 5, 0, 0, 0, 0],
   [6, 0, 7, 5, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [5, 0, 15, 5, 0, 0, 0, 0],
   [5, 0, 9, 5, 0, 0, 0, 0],
   [4, 0, 5, 8, 0, 0, 0, 0],
   [4, 0, 5, 7, 0, 0, 0, 0],
   [5, 0, 5, 8, 0, 0, 0, 0],
   [5, 0, 5, 8, 0, 0, 0, 0],
   [8, 0, 15, 5, 0, 0, 0, 0],
   [6, 0, 23, 6, 0, 0, 0, 0],
   [7, 0, 31, 6, 0, 0, 0, 0],
   [6, 0, 15, 5, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [8, 0, 39, 5, 0, 0, 0, 0],
   [8, 0, 7, 5, 0, 0, 0, 0],
   [8, 0, 15, 5, 0, 0, 0, 0],
   [8, 0, 15, 5, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [8, 0, 39, 5, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [5, 0, 1, 8, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [8, 0, 15, 5, 0, 0, 0, 0],
   [1, 0, 0, 2, 0, 0, 0, 0],
   [0, 0, 0, 0, 0, 0, 0, 0],
   [1, 1, 0, 2, 0, 0, 0, 0],
   [2, 0, 3, 2, 0, 0, 0, 0],
   [3, 0, 1, 3, 0, 0, 0, 2],
   [2, 0, 1, 3, 0, 0, 0, 2],
   [2, 0, 1, 3, 0, 0, 0, 2],
   [2, 0, 1, 3, 0, 0, 0, 2]]

def opTable : ByteArray := ⟨(opRows.flatMap fun r => r.map fun n => n.toUInt8).toArray⟩

/-- The arena schemas, ten u16 each: header bytes, section count, then per section stride, count
offset, maximum, handle-word mask (`nyn_effects_arena_schema`). -/
def schemaRows : List (List Nat) :=
  [[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
   [24, 2, 12, 21, 4, 0, 16, 22, 8, 0],
   [56, 0, 0, 0, 0, 0, 0, 0, 0, 0],
   [8, 1, 48, 0, 255, 6, 0, 0, 0, 0]]

def schemaTable : ByteArray :=
  ⟨(schemaRows.flatMap fun r => r.flatMap fun n => [n.toUInt8, (n / 256).toUInt8]).toArray⟩

/-! ## Helpers -/

def pow2 (k : Nat) : NExpr := i ((2 : Int) ^ k)
def ne (a b : NExpr) : NExpr := bnot (eq a b)
def nodef : NExpr := i (-1)
def isTrue : NExpr := .lit (.bool true)
def isFalse : NExpr := .lit (.bool false)

/-- A recursive function of one int argument, and of two (curried). -/
def rec1 (name x : String) (res : Ty) (body : NExpr) : NExpr := .fn name x .int [] res body
def rec2 (name x y : String) (res : Ty) (body : NExpr) : NExpr :=
  .fn name x .int [] (fnTy [.int] [] res) (.fn (name ++ "_") y .int [] res body)

/-- Bit `k` of the non-negative int `m`: 0 or 1. -/
def bitN (m : NExpr) (k : Nat) : NExpr := imod (idiv m (pow2 k)) (i 2)

/-- Whether the bytes `a` and `b` (masks) have a bit set in common. -/
def sharesBit (a b : NExpr) : NExpr :=
  (List.range 8).foldr (fun k acc => bor (band (eq (bitN a k) (i 1)) (eq (bitN b k) (i 1))) acc) isFalse

/-- The first of the eight payload words for which `f w` is not -1, else -1. -/
def firstOver (f : Nat → NExpr) : NExpr :=
  (List.range 8).foldr
    (fun w rest => let_ s!"r{w}" (f w) (ite (ge (v s!"r{w}") (i 0)) (v s!"r{w}") rest)) nodef

/-- The lowest payload word the mask `m` names, or -1. -/
def lowestWord (m : NExpr) : NExpr :=
  (List.range 8).foldr (fun w rest => ite (eq (bitN m w) (i 1)) (i w) rest) nodef

/-! ## The plan: inspection, preparation, admission -/

/-- Layout of the plan payload `p` (little endian): `0` mode u32, `4` operation count u32, `8` handle
count u64, `16` arena byte count u64, `24` request count u64, `32` arena pointer is null u32, `64`
one byte per operation code: 1 when a handler is registered, `192` the requests (96 bytes each) and
then the arena. -/
def planHeader : Int := 192

/-- The inspection of request `idx`: -1, or the defect code of the first rule it breaks, in nyn's
order.  Every read of the payload is behind the rules that make it safe. -/
def inspectBody : NExpr :=
  let_ "q" (add (i planHeader) (mul (v "idx") (i 96)))
  (let_ "op" (u32at (v "p") (add (v "q") (i 24)))
  (let_ "act" (byteAt (v "p") (add (v "q") (i 28)))
  (let_ "pw" (byteAt (v "p") (add (v "q") (i 29)))
  (let_ "rl" (byteAt (v "p") (add (v "q") (i 30)))
  (let_ "rh" (byteAt (v "p") (add (v "q") (i 31)))
  (let_ "abase" (add (i planHeader) (mul (v "cnt") (i 96)))
  (let_ "tbl" (.lit (.bytes opTable))
  (let_ "row" (.fn "row" "c" .int [] .int (byteAt (v "tbl") (add (mul (v "op") (i 8)) (v "c"))))
  (let_ "pkw" (.fn "pkw" "w" .int [] .int (u64at (v "p") (add (add (v "q") (i 32)) (mul (v "w") (i 8)))))
  -- 1 unknown operation, 2 reserved operation
  (ite (ge (v "op") (v "opc")) (i 0)
  (ite (eq (v "op") (i 0)) (i 1)
  -- 3 the still-reserved halfword bits, 4 active is a mask, 5 payload words, 6 below the row
  (ite (ne (v "rh") (i 0)) (i 2)
  (ite (gt (v "act") (i 1)) (i 3)
  (ite (gt (v "pw") (i 8)) (i 4)
  (ite (lt (v "pw") (app (v "row") (i 0))) (i 5)
  -- 10 no word is both an arena reference and a handle slot, 9 the record's arena mask is the row's
  (ite (sharesBit (v "rl") (app (v "row") (i 2))) (i 10)
  (ite (ne (v "rl") (app (v "row") (i 1))) (i 9)
  -- 6 every declared reference is inside the arena
  (let_ "r6" (firstOver fun w =>
      ite (eq (bitN (v "rl") w) (i 1))
        (let_ "pk" (app (v "pkw") (i w))
          (ite (gt (add (imod (v "pk") (i (2 ^ 32))) (idiv (v "pk") (i (2 ^ 32)))) (v "bc")) (i 6) nodef))
        nodef)
  (ite (ge (v "r6") (i 0)) (v "r6")
  -- 11 the described bytes are as long as their schema computes
  (let_ "sc" (app (v "row") (i 6))
  (let_ "sw" (lowestWord (v "rl"))
  (let_ "sch" (.fn "sch" "k" .int [] .int
      (add (byteAt (.lit (.bytes schemaTable)) (add (mul (v "sc") (i 20)) (mul (v "k") (i 2))))
           (mul (i 256) (byteAt (.lit (.bytes schemaTable)) (add (add (mul (v "sc") (i 20)) (mul (v "k") (i 2))) (i 1))))))
  (let_ "spk" (app (v "pkw") (v "sw"))
  (let_ "soff" (imod (v "spk") (i (2 ^ 32)))
  (let_ "slen" (idiv (v "spk") (i (2 ^ 32)))
  (let_ "sbase" (add (v "abase") (v "soff"))
  (let_ "section" (rec2 "section" "s" "tot" .int
        (ite (bor (lt (v "tot") (i 0)) (le (app (v "sch") (i 1)) (v "s"))) (v "tot")
          (let_ "c" (byteAt (v "p") (add (v "sbase") (app (v "sch") (add (mul (v "s") (i 4)) (i 3)))))
            (ite (gt (v "c") (app (v "sch") (add (mul (v "s") (i 4)) (i 4)))) (i (-1))
              (add (v "tot") (mul (app (v "sch") (add (mul (v "s") (i 4)) (i 2))) (v "c")))))))
  (let_ "r11" (ite (eq (v "sc") (i 0)) nodef
      (ite (lt (v "sw") (i 0)) (i 11)
        (ite (bor (gt (add (v "soff") (v "slen")) (v "bc")) (eq (v "nb") (i 1))) (i 6)
          (let_ "required" (ite (lt (v "slen") (app (v "sch") (i 0))) (i (-1))
              (app2 (v "section") (i 1) (app2 (v "section") (i 0) (app (v "sch") (i 0)))))
            (ite (bor (lt (v "required") (i 0)) (ne (v "required") (v "slen"))) (i 11) nodef)))))
  (ite (ge (v "r11") (i 0)) (v "r11")
  -- 8 every handle word the row declares names a slot of the table
  (let_ "r8" (firstOver fun w =>
      ite (eq (bitN (app (v "row") (i 2)) w) (i 1))
        (ite (ge (app (v "pkw") (i w)) (v "hc")) (i 8) nodef) nodef)
  (ite (ge (v "r8") (i 0)) (v "r8")
  -- 12 every handle word inside a described array names a slot
  (ite (bor (bor (eq (v "sc") (i 0)) (eq (v "nb") (i 1))) (bor (eq (v "slen") (i 0)) (lt (v "slen") (app (v "sch") (i 0))))) nodef
    (let_ "elements" (rec2 "elements" "s" "start" .int
          (ite (le (app (v "sch") (i 1)) (v "s")) nodef
            (let_ "c" (byteAt (v "p") (add (v "sbase") (app (v "sch") (add (mul (v "s") (i 4)) (i 3)))))
            (let_ "stride" (app (v "sch") (add (mul (v "s") (i 4)) (i 2)))
            (let_ "mask" (app (v "sch") (add (mul (v "s") (i 4)) (i 5)))
            (ite (bor (gt (v "c") (app (v "sch") (add (mul (v "s") (i 4)) (i 4))))
                      (gt (add (v "start") (mul (v "c") (v "stride"))) (v "slen"))) nodef
              (let_ "el" (rec1 "el" "e" .int
                  (ite (ge (v "e") (v "c")) nodef
                    (let_ "rw" (firstOver fun w =>
                        (let_ "at" (add (add (v "start") (mul (v "e") (v "stride"))) (i (w * 8)))
                          (ite (band (eq (bitN (v "mask") w) (i 1)) (le (add (v "at") (i 8)) (v "slen")))
                            (ite (ge (u64at (v "p") (add (v "sbase") (v "at"))) (v "hc")) (i 12) nodef) nodef)))
                      (ite (ge (v "rw") (i 0)) (v "rw") (app (v "el") (add (v "e") (i 1)))))))
                (let_ "re" (app (v "el") (i 0))
                  (ite (ge (v "re") (i 0)) (v "re")
                    (app2 (v "elements") (add (v "s") (i 1)) (add (v "start") (mul (v "c") (v "stride")))))))))))))
      (app2 (v "elements") (i 0) (app (v "sch") (i 0))))))))))))))))))))))))))))))))))))

/-- The status byte, the defect (u32 at 1) and the request index (u64 at 5), then `tail`. -/
def planAnswer (status defect index tail : NExpr) : NExpr :=
  cat (setU64 (setU32 (setU8 (zeros (i 13)) (i 0) status) (i 1) defect) (i 5) (u64of index)) tail

/-- The prepared result of request `idx`: the request's id and operation echoed, "not attempted",
or "unsupported" when it is active and no handler is registered; version 2 rows say so in the
envelope.  (`nyn_effect_prepare`, `nyn_effect_admit`.) -/
def recordBody : NExpr :=
  let_ "q" (add (i planHeader) (mul (v "idx") (i 96)))
  (let_ "op" (u32at (v "p") (add (v "q") (i 24)))
  (let_ "act" (byteAt (v "p") (add (v "q") (i 28)))
  (let_ "refused" (band (eq (v "act") (i 1)) (eq (byteAt (v "p") (add (i 64) (v "op"))) (i 0)))
  (let_ "v2" (eq (byteAt (.lit (.bytes opTable)) (add (mul (v "op") (i 8)) (i 7))) (i 2))
  (let_ "r0" (setU32 (setU64 (zeros (i 96)) (i 0) (u64raw (v "p") (v "q"))) (i 24) (v "op"))
  (let_ "r1" (setU8 (v "r0") (i 28) (ite (v "refused") (i 3) (i 2)))
    (ite (v "v2") (setU8 (v "r1") (i 31) (add (i 2) (mul (i 16) (ite (eq (v "act") (i 1)) (i 4) (i 1))))) (v "r1"))))))))

def planBody : NExpr :=
  let_ "opc" (u32at (v "p") (i 4))
  (let_ "hc" (u64at (v "p") (i 8))
  (let_ "bc" (u64at (v "p") (i 16))
  (let_ "cnt" (u64at (v "p") (i 24))
  (let_ "nb" (u32at (v "p") (i 32))
  (let_ "inspect" (.fn "inspect" "idx" .int [] .int inspectBody)
  (let_ "scan" (.fn "scan" "idx" .int [] .int
      (ite (ge (v "idx") (v "cnt")) nodef
        (let_ "d" (app (v "inspect") (v "idx"))
          (ite (ge (v "d") (i 0)) (add (mul (v "idx") (i 16)) (v "d")) (app (v "scan") (add (v "idx") (i 1)))))))
  (let_ "found" (app (v "scan") (i 0))
  (ite (ge (v "found") (i 0))
    (planAnswer (i 1) (imod (v "found") (i 16)) (idiv (v "found") (i 16)) empty)
    (let_ "record" (.fn "record" "idx" .int [] .bytes recordBody)
    (let_ "build" (.fn "build" "lo" .int [] (fnTy [.int] [] .bytes)
        (.fn "build2" "n" .int [] .bytes
          (ite (le (v "n") (i 0)) empty
            (ite (eq (v "n") (i 1)) (app (v "record") (v "lo"))
              (let_ "h" (idiv (v "n") (i 2))
                (cat (app2 (v "build") (v "lo") (v "h"))
                     (app2 (v "build") (add (v "lo") (v "h")) (sub (v "n") (v "h")))))))))
    (let_ "anyRefused" (.fn "anyRefused" "idx" .int [] .int
        (ite (ge (v "idx") (v "cnt")) (i 0)
          (let_ "q" (add (i planHeader) (mul (v "idx") (i 96)))
            (ite (band (eq (byteAt (v "p") (add (v "q") (i 28))) (i 1))
                  (eq (byteAt (v "p") (add (i 64) (u32at (v "p") (add (v "q") (i 24))))) (i 0))) (i 1)
              (app (v "anyRefused") (add (v "idx") (i 1)))))))
    (planAnswer (ite (eq (app (v "anyRefused") (i 0)) (i 1)) (i 2) (i 0)) (i 0) (i 0)
      (app2 (v "build") (i 0) (v "cnt"))))))))))))))

/-! ## The test operations 74 to 81 -/

/-- A ticket slot word's fields (`nyn_effect_ticket_*`). -/
def tGen (w : NExpr) : NExpr := imod w (i (2 ^ 32))
def tProg (w : NExpr) : NExpr := imod (idiv w (i (2 ^ 32))) (i (2 ^ 16))
def tPhase (w : NExpr) : NExpr := imod (idiv w (i (2 ^ 48))) (i 256)
def tFinal (w : NExpr) : NExpr := imod (idiv w (i (2 ^ 56))) (i 2)
def tCompose (g ph pr last : NExpr) : NExpr :=
  add (add (imod g (i (2 ^ 32))) (mul (imod pr (i (2 ^ 16))) (i (2 ^ 32))))
      (add (mul (imod ph (i 256)) (i (2 ^ 48))) (mul (imod last (i 2)) (i (2 ^ 56))))
def tMalformed (w : NExpr) : NExpr := bor (ne (idiv w (i (2 ^ 57))) (i 0)) (ge (tPhase w) (i 5))
def tResolves (w g : NExpr) : NExpr :=
  band (band (bnot (tMalformed w)) (bor (bor (eq (tPhase w) (i 1)) (eq (tPhase w) (i 2))) (eq (tPhase w) (i 3))))
    (band (band (ne g (i 0)) (le g (i 4294967295))) (eq (tGen w) g))

/-- The answer of a test handler: its result, the u64 to store (when `flag` is not 0) and where
(1 the slot of request word 1, 2 the slot of word 0). -/
def testAnswer (res put flag : NExpr) : NExpr :=
  cat res (cat (setU64 (zeros (i 8)) (i 0) (u64of put)) (setU8 (zeros (i 1)) (i 0) flag))

/-- A version 2 answer: state, failure, event; an event carries the ticket in three payload words. -/
def asyncAns (res st fl ev slot gen : NExpr) : NExpr :=
  let_ "a1" (setU8 (setU8 res (i 31) (add (mul st (i 16)) (i 2))) (i 28) fl)
    (ite (eq ev (i 0)) (setU8 (v "a1") (i 29) (i 0))
      (setU8 (setU64 (setU64 (setU64 (v "a1") (i 32) (u64of slot)) (i 40) (u64of gen)) (i 48) (u64of ev)) (i 29) (i 3)))

/-- A ticketed verb that does not apply: stale, retired or not a ticket slot word. -/
def asyncRefuse (res word slot gen : NExpr) : NExpr :=
  testAnswer (asyncAns res (i 4) (ite (tMalformed word) (i 7) (i 10))
      (ite (bor (eq gen (i 0)) (gt gen (i 4294967295))) (i 0) (i 8)) slot gen) (i 0) (i 0)

/-- `fx.run 4 code count p`: `p` is the request (96), its prepared result (96), the u64 the handler
reads (a handle slot's word) at 192 and, for the arena test, the arena range from 200. -/
def testBody : NExpr :=
  let_ "req" (slice (v "p") (i 0) (i 96))
  (let_ "res" (slice (v "p") (i 96) (i 96))
  (let_ "aux" (u64at (v "p") (i 192))
  (let_ "w0" (u64at (v "req") (i 32))
  (let_ "w1" (u64at (v "req") (i 40))
  (let_ "w2" (u64at (v "req") (i 48))
  (let_ "wr" (v "aux")
  (ite (eq (v "kind") (i 74))
    -- counter: the count of calls so far, and the first word echoed
    (testAnswer (setU8 (setU8 (setU8 (setU64 (setU64 (v "res") (i 32) (v "ident")) (i 40) (u64raw (v "req") (i 32)))
        (i 29) (i 2)) (i 28) (i 1)) (i 30) (i 1)) (i 0) (i 0))
  (ite (eq (v "kind") (i 76))
    -- arena: the sum of the bytes of the range, and its length
    (let_ "sum" (rec2 "sum" "k" "acc" .int
        (ite (ge (v "k") (sub (blen (v "p")) (i 200))) (v "acc")
          (app2 (v "sum") (add (v "k") (i 1)) (add (v "acc") (byteAt (v "p") (add (i 200) (v "k")))))))
      (testAnswer (setU8 (setU8 (setU64 (setU64 (v "res") (i 32) (u64of (app2 (v "sum") (i 0) (i 0))))
          (i 40) (u64of (idiv (v "w0") (i (2 ^ 32))))) (i 29) (i 2)) (i 28) (i 1)) (i 0) (i 0)))
  (ite (eq (v "kind") (i 77))
    -- handle: read the slot of word 0 (`aux`), write it plus one to the slot of word 1
    (let_ "auxr" (u64raw (v "p") (i 192))
    (let_ "plus" (ite (ne (v "aux") (i 0)) (.prim .u64Add [v "auxr", u64of (i 1)]) (u64of (i 0)))
      (cat
        (ite (eq (v "aux") (i 0))
          (setU8 (setU8 (setU64 (setU64 (v "res") (i 32) (v "auxr")) (i 40) (v "plus")) (i 29) (i 2)) (i 28) (i 5))
          (setU8 (setU8 (setU8 (setU64 (setU64 (v "res") (i 32) (v "auxr")) (i 40) (v "plus")) (i 29) (i 2)) (i 28) (i 1)) (i 30) (i 1)))
        (cat (setU64 (zeros (i 8)) (i 0) (v "plus")) (setU8 (zeros (i 1)) (i 0) (i 1))))))
  (ite (eq (v "kind") (i 78))
    -- begin: slot, polls to completion, generation limit
    (ite (tMalformed (v "wr")) (testAnswer (asyncAns (v "res") (i 4) (i 7) (i 0) (v "w0") (i 0)) (i 0) (i 0))
    (ite (eq (tPhase (v "wr")) (i 4)) (testAnswer (asyncAns (v "res") (i 4) (i 8) (i 0) (v "w0") (i 0)) (i 0) (i 0))
    (ite (ne (tPhase (v "wr")) (i 0)) (testAnswer (asyncAns (v "res") (i 4) (i 6) (i 0) (v "w0") (i 0)) (i 0) (i 0))
    (ite (bor (bor (eq (v "w2") (i 0)) (gt (v "w2") (i 4294967295))) (bor (eq (v "w1") (i 0)) (gt (v "w1") (i 65535))))
      (testAnswer (asyncAns (v "res") (i 4) (i 7) (i 0) (v "w0") (i 0)) (i 0) (i 0))
    (let_ "next" (ite (ge (tGen (v "wr")) (v "w2")) (i 0) (add (tGen (v "wr")) (i 1)))
      (ite (eq (v "next") (i 0))
        (testAnswer (asyncAns (v "res") (i 4) (i 8) (i 0) (v "w0") (i 0)) (tCompose (i 0) (i 4) (i 0) (i 0)) (i 2))
        (testAnswer (asyncAns (v "res") (i 3) (i 0) (i 1) (v "w0") (v "next"))
          (tCompose (v "next") (i 1) (v "w1") (ite (ge (v "next") (v "w2")) (i 1) (i 0))) (i 2))))))))
  -- poll, cancel, acknowledge: words slot and generation
  (ite (bnot (tResolves (v "wr") (v "w1"))) (asyncRefuse (v "res") (v "wr") (v "w0") (v "w1"))
  (ite (eq (v "kind") (i 79))
    (ite (band (eq (tPhase (v "wr")) (i 1)) (gt (tProg (v "wr")) (i 1)))
      (testAnswer (asyncAns (v "res") (i 3) (i 0) (i 2) (v "w0") (v "w1"))
        (tCompose (tGen (v "wr")) (i 1) (sub (tProg (v "wr")) (i 1)) (tFinal (v "wr"))) (i 2))
    (ite (eq (tPhase (v "wr")) (i 1))
      (testAnswer (asyncAns (v "res") (i 2) (i 1) (i 4) (v "w0") (v "w1"))
        (tCompose (tGen (v "wr")) (i 3) (tProg (v "wr")) (tFinal (v "wr"))) (i 2))
    (ite (eq (tPhase (v "wr")) (i 2))
      (testAnswer (asyncAns (v "res") (i 4) (i 9) (i 5) (v "w0") (v "w1"))
        (tCompose (tGen (v "wr")) (i 3) (tProg (v "wr")) (tFinal (v "wr"))) (i 2))
      (testAnswer (asyncAns (v "res") (i 4) (i 7) (i 8) (v "w0") (v "w1")) (i 0) (i 0)))))
  (ite (eq (v "kind") (i 80))
    (ite (eq (tPhase (v "wr")) (i 3))
      (testAnswer (asyncAns (v "res") (i 4) (i 7) (i 8) (v "w0") (v "w1")) (i 0) (i 0))
      (testAnswer (asyncAns (v "res") (i 3) (i 0) (i 3) (v "w0") (v "w1"))
        (tCompose (tGen (v "wr")) (i 2) (tProg (v "wr")) (tFinal (v "wr"))) (i 2)))
    -- acknowledge (81)
    (ite (ne (tPhase (v "wr")) (i 3))
      (testAnswer (asyncAns (v "res") (i 4) (i 6) (i 8) (v "w0") (v "w1")) (i 0) (i 0))
      (ite (eq (tFinal (v "wr")) (i 1))
        (testAnswer (asyncAns (v "res") (i 2) (i 1) (i 7) (v "w0") (v "w1")) (tCompose (i 0) (i 4) (i 0) (i 0)) (i 2))
        (testAnswer (asyncAns (v "res") (i 2) (i 1) (i 6) (v "w0") (v "w1"))
          (tCompose (tGen (v "wr")) (i 0) (i 0) (i 0)) (i 2)))))))))))))))))

/-- The selectors 3 to 6, then `rest`. -/
def coreSelectors (rest : NExpr) : NExpr :=
  ite (eq (v "sel") (i 3)) planBody
  (ite (eq (v "sel") (i 4)) testBody
  (ite (eq (v "sel") (i 5)) (ite (lt (v "kind") (v "rc")) (slice (.lit (.bytes opTable)) (mul (v "kind") (i 8)) (i 8)) empty)
  (ite (eq (v "sel") (i 6)) (ite (lt (v "kind") (i 4)) (slice (.lit (.bytes schemaTable)) (mul (v "kind") (i 20)) (i 20)) empty)
    rest)))

/-! ## The entry -/

/-- `fx.run sel kind ident payload rc rb`: see the module comments of `NynPlugin.FxFile` (selectors
0 to 2: the file family, the write family, the delivery of finished reads) and this file (3 to 6). -/
def runDef : DefId × Ty × NExpr :=
  ("fx.run", fnTy [.int, .int, .u64, .bytes, .int, .int] fxEffs .bytes,
   lamsE [("sel", .int), ("kind", .int), ("ident", .u64), ("p", .bytes), ("rc", .int), ("rb", .int)]
     fxEffs .bytes
     (let_ "n" (blen (v "p"))
       (ite (eq (v "sel") (i 0)) fileBody
       (ite (eq (v "sel") (i 1)) writeBody
       (ite (eq (v "sel") (i 2)) deliverBody
         (coreSelectors (.fail .bytes "fx.run: unknown selector")))))))

/-- Every definition of the nyn executor, for a snapshot. -/
def defs : List (DefId × Ty × NExpr) := [utf8Def, runDef]

end NynPlugin.Fx
