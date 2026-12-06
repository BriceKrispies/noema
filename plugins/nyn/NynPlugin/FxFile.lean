import Noema.Build.Named
import Noema.Authority.Host
/-!
# nyn's file and write families as Noema definitions (WG-6308, milestone F1)

nyn's effect executor (`executors/effect/nyn_effects.c`, `nyn_effect_file.h`,
`nyn_effect_file_async.h`) performs the file family (4) and the write family (6) of a program step.
Here every decision of those two families is a Noema definition: how a payload is decoded, which
request is refused as a bad path, which limits apply, the order of the steps of a replace, the status
a failure is given, the layout of each reply and of the finished asynchronous reads delivered to a
step.  The only C is the shim `codegen/runtime/noema_fx_file.c` (open, read, write, move, remove,
reader threads, standard streams, native memory descriptors), reached through the default-denied host
kinds `Noema.Authority.Kind.fileRead` ... `memBlock`, and the glue `plugins/nyn/runtime/noema_fx_nyn.c`
that exposes these definitions under nyn's executor symbols.

## The entry

`fx.run (sel : int) (ident : u64) (payload : bytes) (rc rb : int) : bytes` is the program's only
entry; the glue calls it with

* `sel` 0 for a file command: `payload` is the command payload, `ident` the command identity, and
  the command's kind is the first u32 of the extra argument (see below), `rc` and `rb` the room left
  in the reply queue (events and bytes);
* `sel` 1 for a write-family command;
* `sel` 2 for the delivery of finished asynchronous reads: `payload` holds four u32 (queue capacity
  in events, capacity in bytes, `max_count`, `max_bytes`), `rc` and `rb` the queue's current counts.

For `sel` 0 and 1 the command's kind is passed in `ident`'s companion: the payload is prefixed by the
four bytes of the kind (u32, little endian), so the entry keeps one uniform signature.

The answer is bytes: byte 0 is the disposition (0 a reply follows, 1 handled and silent, 2 no room),
then for a reply the u32 reply kind and the reply payload.  For `sel` 2 the answer is a sequence of
records `u32 kind | u64 identity | u32 payload length | payload`, one per delivered read.
-/
namespace NynPlugin.Fx

open Noema Noema.Authority

/-! ## Constants of nyn's ABI (`nyn_effects.h`, `nyn_effect_file.h`) -/

def readLimit : Int := 256 * 1024 * 1024
def pathUnits : Int := 256
def replyCapacity : Int := 65536
def unsupportedKind : Int := 4294967295

def stOk : Int := 0
def stNotFound : Int := 1
def stDenied : Int := 2
def stDiskFull : Int := 3
def stOther : Int := 4
def stBadPath : Int := 5
def stTooLarge : Int := 6
def stOutOfRange : Int := 7

/-- Every host operation the definitions perform. -/
def fxEffs : List EffId :=
  ["host.file.read", "host.file.write", "host.file.move", "host.file.remove", "host.file.readbegin",
   "host.file.readpoll", "host.stream.write", "host.mem.read", "host.mem.block"]

/-! ## Construction helpers -/

section
def iTy : Ty := .int

def fnTy : List Ty → List EffId → Ty → Ty
  | [], _, r => r
  | [a], e, r => .arrow a e r
  | a :: as, e, r => .arrow a [] (fnTy as e r)

/-- Curried lambdas; the innermost carries the effects. -/
def lamsE : List (String × Ty) → List EffId → Ty → NExpr → NExpr
  | [], _, _, body => body
  | [(x, d)], e, res, body => .fn "_self" x d e res body
  | (x, d) :: xs, e, res, body => .fn "_self" x d [] (fnTy (xs.map (·.2)) e res) (lamsE xs e res body)

def v (x : String) : NExpr := N.v x
def i (n : Int) : NExpr := N.int n
def add (a b : NExpr) : NExpr := N.add a b
def sub (a b : NExpr) : NExpr := N.sub a b
def mul (a b : NExpr) : NExpr := N.mul a b
def lt (a b : NExpr) : NExpr := N.lt a b
def le (a b : NExpr) : NExpr := N.le a b
def gt (a b : NExpr) : NExpr := N.lt b a
def ge (a b : NExpr) : NExpr := N.le b a
def eq (a b : NExpr) : NExpr := N.eq a b
def band (a b : NExpr) : NExpr := .prim .boolAnd [a, b]
def bor (a b : NExpr) : NExpr := .prim .boolOr [a, b]
def bnot (a : NExpr) : NExpr := .prim .boolNot [a]
def idiv (a b : NExpr) : NExpr := .prim .intDiv [a, b]
def imod (a b : NExpr) : NExpr := .prim .intMod [a, b]
def ite (c t e : NExpr) : NExpr := .ite c t e
def let_ (x : String) (a b : NExpr) : NExpr := .letE x a b
def app (f a : NExpr) : NExpr := .app f a
def app2 (f a b : NExpr) : NExpr := N.app2 f a b
def app3 (f a b c : NExpr) : NExpr := N.app3 f a b c
def app4 (f a b c d : NExpr) : NExpr := .app (N.app3 f a b c) d
def ref (d : DefId) : NExpr := .ref d []

/-- Bytes of the buffer `b`: `byteAt`, little-endian `u32at` and `u64at`, as ints. -/
def byteAt (b o : NExpr) : NExpr := .prim (.iToInt .u8) [.prim (.bytesGet (.int .u8)) [b, o]]
def u32at (b o : NExpr) : NExpr := .prim (.iToInt .u32) [.prim (.bytesGet (.int .u32)) [b, o]]
def u64raw (b o : NExpr) : NExpr := .prim (.bytesGet (.int .u64)) [b, o]
def u64at (b o : NExpr) : NExpr := .prim .u64ToInt [u64raw b o]
def blen (b : NExpr) : NExpr := .prim .bytesLen [b]
def slice (b o n : NExpr) : NExpr := .prim .bytesSlice [b, o, n]
def cat (a b : NExpr) : NExpr := .prim .bytesConcat [a, b]
def zeros (n : NExpr) : NExpr := .prim .bytesMake [n, .lit (.u8 0)]
def setU8 (b o x : NExpr) : NExpr := .prim (.bytesSet (.int .u8)) [b, o, .prim (.iOfInt .u8) [x]]
def setU32 (b o x : NExpr) : NExpr := .prim (.bytesSet (.int .u32)) [b, o, .prim (.iOfInt .u32) [x]]
def setU64 (b o x : NExpr) : NExpr := .prim (.bytesSet (.int .u64)) [b, o, x]
def u64of (x : NExpr) : NExpr := .prim .u64OfInt [x]
def empty : NExpr := .lit (.bytes ByteArray.empty)
def strOf (b : NExpr) : NExpr := .prim .strOfBytes [b]

/-! ## Replies -/

/-- `disp(1) kind(4)`: the front of every answer. -/
def front (disp kind : NExpr) : NExpr :=
  let_ "f" (zeros (i 5)) (setU32 (setU8 (v "f") (i 0) disp) (i 1) kind)

/-- A reply with a body that has no status header (unsupported, the write family's events). -/
def replyRaw (kind body : NExpr) : NExpr := cat (front (i 0) kind) body

/-- `status(4) os(4)` and then `body`: the payload of a file reply. -/
def replyStatusBody (status os body : NExpr) : NExpr :=
  cat (let_ "h" (zeros (i 8)) (setU32 (setU32 (v "h") (i 0) status) (i 4) os)) body

/-- A file reply. -/
def replyStatus (kind status os body : NExpr) : NExpr := replyRaw kind (replyStatusBody status os body)

def silent : NExpr := front (i 1) (i 0)
def noRoom : NExpr := front (i 2) (i 0)

/-! ## UTF-8 -/

/-- `cont at left point`: the point after `left` continuation bytes from `at`, or -1. -/
def contBody : NExpr :=
  .fn "cont" "at" .int [] (fnTy [.int, .int] [] .int)
   (lamsE [("left", .int), ("point", .int)] [] .int
     (ite (eq (v "left") (i 0)) (v "point")
       (ite (eq (idiv (byteAt (v "b") (v "at")) (i 64)) (i 2))
         (app3 (v "cont") (add (v "at") (i 1)) (sub (v "left") (i 1))
           (add (mul (v "point") (i 64)) (imod (byteAt (v "b") (v "at")) (i 64))))
         (i (-1)))))

/-- `go at units`: the UTF-16 units of the well-formed UTF-8 in `b[at, stop)`, or -1 (no overlong
form, no surrogate, nothing above U+10FFFF, no truncated sequence). -/
def goBody : NExpr :=
  .fn "go" "at" .int [] (fnTy [.int] [] .int)
  (lamsE [("units", .int)] [] .int
    (ite (ge (v "at") (v "stop")) (v "units")
      (let_ "lead" (byteAt (v "b") (v "at"))
        (ite (lt (v "lead") (i 128)) (app2 (v "go") (add (v "at") (i 1)) (add (v "units") (i 1)))
          (let_ "extra" (ite (band (ge (v "lead") (i 194)) (le (v "lead") (i 223))) (i 1)
              (ite (band (ge (v "lead") (i 224)) (le (v "lead") (i 239))) (i 2)
                (ite (band (ge (v "lead") (i 240)) (le (v "lead") (i 244))) (i 3) (i 0))))
          (ite (eq (v "extra") (i 0)) (i (-1))
          (ite (le (sub (v "stop") (v "at")) (v "extra")) (i (-1))
            (let_ "p0" (ite (eq (v "extra") (i 1)) (imod (v "lead") (i 32))
                (ite (eq (v "extra") (i 2)) (imod (v "lead") (i 16)) (imod (v "lead") (i 8))))
            (let_ "floor" (ite (eq (v "extra") (i 1)) (i 128)
                (ite (eq (v "extra") (i 2)) (i 2048) (i 65536)))
            (let_ "point" (app3 (v "cont") (add (v "at") (i 1)) (v "extra") (v "p0"))
              (ite (bor (lt (v "point") (i 0))
                  (bor (lt (v "point") (v "floor"))
                    (bor (gt (v "point") (i 1114111))
                      (band (ge (v "point") (i 55296)) (le (v "point") (i 57343))))))
                (i (-1))
                (app2 (v "go") (add (add (v "at") (v "extra")) (i 1))
                  (add (v "units") (ite (ge (v "point") (i 65536)) (i 2) (i 1)))))))))))))))

/-- `fx.utf8 b off len`: the UTF-16 units of `b[off, off + len)`, or -1 when it is not UTF-8. -/
def utf8Def : DefId × Ty × NExpr :=
  ("fx.utf8", fnTy [.bytes, .int, .int] [] .int,
   lamsE [("b", .bytes), ("off", .int), ("len", .int)] [] .int
     (let_ "stop" (add (v "off") (v "len"))
       (let_ "cont" contBody
         (let_ "go" goBody (app2 (v "go") (v "off") (i 0))))))

/-! ## Host operations -/

def con (t : TypeId) (args : List NExpr) : NExpr := .con t [] 0 args

def pRead (path : NExpr) (ranged : Int) (off len lim : NExpr) : NExpr :=
  .perform "host.file.read" (con FileReadTy [path, i ranged, off, len, lim])
def pWrite (path data start len : NExpr) (mode : Int) (off : NExpr) (parents : Int) : NExpr :=
  .perform "host.file.write" (con FileWriteTy [path, data, start, len, i mode, off, i parents])
def pMove (a b : NExpr) : NExpr := .perform "host.file.move" (con FileMoveTy [a, b])
def pRemove (p : NExpr) : NExpr := .perform "host.file.remove" p
def pBegin (id path off len lim : NExpr) : NExpr :=
  .perform "host.file.readbegin" (con FileAsyncTy [id, path, off, len, lim])
def pPoll : NExpr := .perform "host.file.readpoll" N.unit
def pStream (stream data start len : NExpr) : NExpr :=
  .perform "host.stream.write" (con StreamWriteTy [stream, data, start, len])
def pMemRead (addr len : NExpr) : NExpr := .perform "host.mem.read" (con MemReadTy [addr, len])
def pBlock (data : NExpr) : NExpr := .perform "host.mem.block" data

/-! ## Status of an outcome (`nyn_file_status_errno`, `nyn_file_status_win`) -/

/-- The C library's `errno` as nyn's status. -/
def errStatus (e : NExpr) : NExpr :=
  ite (bor (eq e (i 2)) (eq e (i 20))) (i stNotFound)
  (ite (bor (eq e (i 13)) (eq e (i 21))) (i stDenied)
  (ite (eq e (i 28)) (i stDiskFull) (i stOther)))

/-- The system's last-error code as nyn's status. -/
def winStatus (e : NExpr) : NExpr :=
  ite (bor (eq e (i 2)) (eq e (i 3))) (i stNotFound)
  (ite (eq e (i 5)) (i stDenied)
  (ite (bor (eq e (i 39)) (eq e (i 112))) (i stDiskFull) (i stOther)))

/-- Take `fo` (a `host.FileOut`) apart: `k` receives the status nyn's reply carries, the system code
it carries beside it, and the bytes read. -/
def withOut (fo : NExpr) (k : NExpr → NExpr → NExpr → NExpr) : NExpr :=
  .case fo [(["st0", "os0", "dt0"],
    let_ "st" (ite (eq (v "st0") (i 0)) (i 0)
        (ite (eq (v "st0") (i 1)) (errStatus (v "os0"))
          (ite (eq (v "st0") (i 2)) (winStatus (v "os0")) (v "st0"))))
    (let_ "os" (ite (bor (eq (v "st0") (i 1)) (eq (v "st0") (i 2))) (v "os0") (i 0))
      (k (v "st") (v "os") (v "dt0"))))]

/-- True when `units` (from `fx.utf8`) is not a usable path: empty, not UTF-8 or too long. -/
def badPath (units : NExpr) : NExpr := bor (lt units (i 1)) (gt units (i pathUnits))

def pathOf (p off len : NExpr) : NExpr := strOf (slice p off len)

def ans (kind : NExpr) (status os : Int) : NExpr := replyStatus kind (i status) (i os) empty

/-- The 16-byte descriptor (address, length) of a block handed to the program. -/
def descriptor (addr len : NExpr) : NExpr := setU64 (setU64 (zeros (i 16)) (i 0) addr) (i 8) len

/-! ## The file family (4) -/

/-- READ_RANGE_REF (kind 8, `nyn_program_read_range`). -/
def rangeBody : NExpr :=
  ite (lt (v "n") (i 16)) (ans (i 8) stBadPath 0)
  (let_ "units" (app3 (ref "fx.utf8") (v "p") (i 16) (sub (v "n") (i 16)))
  (ite (badPath (v "units")) (ans (i 8) stBadPath 0)
  (ite (bor (lt (v "rc") (i 1)) (lt (v "rb") (i 24))) noRoom
  (withOut (pRead (pathOf (v "p") (i 16) (sub (v "n") (i 16))) 1 (u64raw (v "p") (i 0))
      (u64raw (v "p") (i 8)) (u64of (i readLimit)))
    fun st os dt =>
      ite (eq st (i 0))
        (let_ "addr" (pBlock dt)
          (replyStatus (i 8) (i 0) (i 0) (descriptor (v "addr") (u64raw (v "p") (i 8)))))
        (replyStatus (i 8) st os empty)))))

/-- READ_RANGE_ASYNC (kind 10, `nyn_program_read_range_async`): checked here, read on a reader thread. -/
def asyncBody : NExpr :=
  ite (lt (v "n") (i 16)) (ans (i 8) stBadPath 0)
  (let_ "units" (app3 (ref "fx.utf8") (v "p") (i 16) (sub (v "n") (i 16)))
  (ite (badPath (v "units")) (ans (i 8) stBadPath 0)
  (ite (eq (pBegin (v "ident") (pathOf (v "p") (i 16) (sub (v "n") (i 16)))
      (u64raw (v "p") (i 0)) (u64raw (v "p") (i 8)) (u64of (i readLimit))) (i 1))
    silent (ans (i 8) stTooLarge 0))))

/-- WRITE_AT_REF (kind 9, `nyn_program_write_at`); its reply has kind CREATE_WRITE (3). -/
def writeAtBody : NExpr :=
  ite (lt (v "n") (i 28)) (ans (i 3) stBadPath 0)
  (let_ "declared" (u32at (v "p") (i 0))
  (ite (gt (v "declared") (sub (v "n") (i 28))) (ans (i 3) stBadPath 0)
  (let_ "at" (add (i 4) (v "declared"))
  (let_ "length" (u64at (v "p") (add (v "at") (i 16)))
  (ite (gt (v "length") (i readLimit)) (ans (i 3) stTooLarge 0)
  (let_ "units" (app3 (ref "fx.utf8") (v "p") (i 4) (v "declared"))
  (ite (badPath (v "units")) (ans (i 3) stBadPath 0)
  (let_ "data" (pMemRead (u64raw (v "p") (add (v "at") (i 8))) (u64raw (v "p") (add (v "at") (i 16))))
  (withOut (pWrite (pathOf (v "p") (i 4) (v "declared")) (v "data") (i 0) (v "length") 3
      (u64raw (v "p") (v "at")) 1)
    fun st os _ => replyStatus (i 3) st os empty)))))))))

/-- Replace `path` with `data`: write `<path>.tmp` whole, then move it over `path`; a failure
before the move removes the temporary and leaves `path` as it was. -/
def replaceBody : NExpr :=
  let_ "tmp" (.prim .strAppend [v "path", .lit (.str ".tmp")])
  (withOut (pWrite (v "tmp") (v "data") (i 0) (blen (v "data")) 0 (u64of (i 0)) 0)
    fun st os _ =>
      ite (bnot (eq st (i 0)))
        (let_ "_r" (pRemove (v "tmp")) (replyStatus (v "rk") st os empty))
        (withOut (pMove (v "tmp") (v "path"))
          fun st2 os2 _ =>
            ite (eq st2 (i 0)) (replyStatus (v "rk") (i 0) (i 0) empty)
              (let_ "_r" (pRemove (v "tmp")) (replyStatus (v "rk") st2 os2 empty))))

/-- The inline and by-reference reads and writes (kinds 0 to 7, `nyn_program_file`). -/
def genericBody : NExpr :=
  let_ "k" (ite (eq (v "kind") (i 7)) (i 4) (v "kind"))
  (let_ "rk" (ite (eq (v "kind") (i 5)) (i 2) (ite (eq (v "kind") (i 6)) (i 3) (v "kind")))
  (let_ "isw" (bor (bor (eq (v "k") (i 1)) (eq (v "k") (i 2)))
      (bor (eq (v "k") (i 3)) (bor (eq (v "k") (i 5)) (eq (v "k") (i 6)))))
  (let_ "isref" (bor (eq (v "k") (i 5)) (eq (v "k") (i 6)))
  (ite (bnot (bor (v "isw") (bor (eq (v "k") (i 0)) (eq (v "k") (i 4)))))
    (replyRaw (i unsupportedKind) empty)
  (let_ "tail" (ite (v "isref") (i 16) (i 0))
  (ite (band (v "isw") (lt (v "n") (add (i 4) (v "tail")))) (ans (v "rk") stBadPath 0)
  (let_ "declared" (ite (v "isw") (u32at (v "p") (i 0)) (i 0))
  (ite (band (v "isw") (gt (v "declared") (sub (sub (v "n") (i 4)) (v "tail")))) (ans (v "rk") stBadPath 0)
  (let_ "plen" (ite (v "isw") (v "declared") (v "n"))
  (let_ "poff" (ite (v "isw") (i 4) (i 0))
  (let_ "at" (add (i 4) (v "declared"))
  (let_ "dlen" (ite (v "isref") (u64at (v "p") (add (v "at") (i 8)))
      (ite (v "isw") (sub (sub (v "n") (i 4)) (v "declared")) (i 0)))
  (ite (band (v "isref") (gt (v "dlen") (i readLimit))) (ans (v "rk") stTooLarge 0)
  (let_ "units" (app3 (ref "fx.utf8") (v "p") (v "poff") (v "plen"))
  (ite (badPath (v "units")) (ans (v "rk") stBadPath 0)
  (let_ "path" (pathOf (v "p") (v "poff") (v "plen"))
  (ite (eq (v "k") (i 4))
    -- READ_REF: the reply must have room before the file is read
    (ite (bor (lt (v "rc") (i 1)) (lt (v "rb") (i 24))) noRoom
      (withOut (pRead (v "path") 0 (u64of (i 0)) (u64of (i 0)) (u64of (i readLimit)))
        fun st os dt =>
          ite (eq st (i 0))
            (let_ "addr" (pBlock dt)
              (replyStatus (v "rk") (i 0) (i 0) (descriptor (v "addr") (u64of (blen dt)))))
            (replyStatus (v "rk") st os empty)))
  (ite (eq (v "k") (i 0))
    -- READ: the bytes ride in the reply, so they must fit what is left of the queue's bytes
    (withOut (pRead (v "path") 2 (u64of (i 0)) (u64of (i 0)) (u64of (i (replyCapacity - 8))))
      fun st os dt =>
        ite (band (eq st (i 0))
            (bor (lt (v "rb") (i 8)) (gt (blen dt) (sub (v "rb") (i 8)))))
          (replyStatus (v "rk") (i stTooLarge) (i 0) empty)
          (ite (eq st (i 0)) (replyStatus (v "rk") (i 0) (i 0) dt)
            (replyStatus (v "rk") st os empty)))
  (let_ "data" (ite (v "isref")
      (pMemRead (u64raw (v "p") (v "at")) (u64raw (v "p") (add (v "at") (i 8))))
      (slice (v "p") (v "at") (v "dlen")))
  (ite (bor (eq (v "k") (i 2)) (eq (v "k") (i 5))) replaceBody
    (ite (bor (eq (v "k") (i 3)) (eq (v "k") (i 6)))
      (withOut (pWrite (v "path") (v "data") (i 0) (blen (v "data")) 0 (u64of (i 0)) 1)
        fun st os _ => replyStatus (v "rk") st os empty)
      (withOut (pWrite (v "path") (v "data") (i 0) (blen (v "data")) 0 (u64of (i 0)) 0)
        fun st os _ => replyStatus (v "rk") st os empty))))))))))))))))))))))

/-- A file command by kind. -/
def fileBody : NExpr :=
  ite (eq (v "kind") (i 8)) rangeBody
  (ite (eq (v "kind") (i 10)) asyncBody
  (ite (eq (v "kind") (i 9)) writeAtBody genericBody))

/-! ## The write family (6) -/

/-- `nyn_program_write`: a UTF-8 text to standard output (1) or error (2); success is silent, every
failure is a WRITE_FAILED event (kind 1), carrying the stream when the text is not UTF-8. -/
def writeBody : NExpr :=
  let failed : NExpr := replyRaw (i 1) empty
  ite (bnot (band (eq (v "kind") (i 0)) (ge (v "n") (i 4)))) failed
  (let_ "stream" (u32at (v "p") (i 0))
  (ite (lt (app3 (ref "fx.utf8") (v "p") (i 4) (sub (v "n") (i 4))) (i 0))
    (replyRaw (i 1) (setU32 (zeros (i 4)) (i 0) (v "stream")))
    (ite (bor (eq (v "stream") (i 1)) (eq (v "stream") (i 2)))
      (ite (pStream (v "stream") (v "p") (i 4) (sub (v "n") (i 4))) silent failed)
      failed)))

/-! ## Delivery of finished asynchronous reads (`nyn_aread_deliver`) -/

/-- The replies of the reads that finished, while the queue has room: `payload` holds four u32
(capacity in events and bytes, `max_count`, `max_bytes`), `rc` and `rb` the queue's counts. -/
def deliverBody : NExpr :=
  let_ "cap" (u32at (v "p") (i 0))
  (let_ "bcap" (u32at (v "p") (i 4))
  (let_ "maxc" (u32at (v "p") (i 8))
  (let_ "maxb" (u32at (v "p") (i 12))
  (let_ "go" (.fn "go" "count" .int [] (fnTy [.int, .bytes] fxEffs .bytes)
    (lamsE [("bytes", .int), ("acc", .bytes)] fxEffs .bytes
      (ite (bor (bor (ge (v "count") (v "cap")) (lt (sub (v "bcap") (v "bytes")) (i 24)))
          (bor (ge (v "count") (v "maxc")) (lt (v "maxb") (add (v "bytes") (i 24)))))
        (v "acc")
        (.case pPoll [(["id", "st0", "os0", "dt0"],
          ite (eq (v "st0") (i (-1))) (v "acc")
            (withOut (.con FileOutTy [] 0 [v "st0", v "os0", v "dt0"])
              fun st os dt =>
                let_ "body" (ite (eq st (i 0))
                    (replyStatusBody (i 0) (i 0) (descriptor (pBlock dt) (u64of (blen dt))))
                    (replyStatusBody st os empty))
                (let_ "rec" (let_ "h" (zeros (i 16))
                    (setU32 (setU64 (setU32 (v "h") (i 0) (i 8)) (i 4) (v "id")) (i 12) (blen (v "body"))))
                  (app3 (v "go") (add (v "count") (i 1)) (add (v "bytes") (blen (v "body")))
                    (cat (v "acc") (cat (v "rec") (v "body")))))))])))) 
  (cat (front (i 0) (i 0)) (app3 (v "go") (v "rc") (v "rb") empty))))))

/-! ## The entry -/

/-- `fx.run sel kind ident payload rc rb`: see the module comment. -/
def runDef : DefId × Ty × NExpr :=
  ("fx.run", fnTy [.int, .int, .u64, .bytes, .int, .int] fxEffs .bytes,
   lamsE [("sel", .int), ("kind", .int), ("ident", .u64), ("p", .bytes), ("rc", .int), ("rb", .int)]
     fxEffs .bytes
     (let_ "n" (blen (v "p"))
       (ite (eq (v "sel") (i 0)) fileBody
       (ite (eq (v "sel") (i 1)) writeBody
       (ite (eq (v "sel") (i 2)) deliverBody (.fail .bytes "fx.run: unknown selector"))))))

/-- Every definition of the nyn file and write families, for a snapshot. -/
def defs : List (DefId × Ty × NExpr) := [utf8Def, runDef]

end

end NynPlugin.Fx
