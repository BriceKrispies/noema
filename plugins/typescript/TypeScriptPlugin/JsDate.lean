import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsNum
/-!
# `Date` (WG-6651, owner decisions D19 and D20 of `docs/proposals/js-layer3-synthesis.md`)

A Date object is the value `js.Value.date t` (constructor 19), `t` its time value: a binary64 number, NaN for an invalid
date, otherwise an integer of magnitude at most 8.64e15 (ECMA-262 21.4.1). The oracle runs Node with `TZ=UTC`, so the local
time zone is UTC: LocalTime and UTC are the identity, `getTimezoneOffset` is `0`.

The definitions follow ECMA-262 21.4.1:

* `js.date.clip` is TimeClip (21.4.1.31); `js.date.build7` is `TimeClip(MakeDate(MakeDay(y, m, d), MakeTime(h, mi, s, ms)))`,
  with MakeTime in binary64 as the specification writes it (21.4.1.27) and MakeDay in exact integers (21.4.1.28, with
  V8's argument bounds: a year beyond 1000000 or a month beyond 10000000 is NaN); `js.date.ctor7` is the same with the
  two-digit year mapping of the constructor and `Date.UTC`.
* The getters decompose the time value by exact integer arithmetic (the proleptic Gregorian calendar of days from the
  epoch, Hinnant's civil-date algorithm), with the weekday `(Day + 4) mod 7`.
* `js.date.parseIso` reads the ISO date-time strings of 21.4.1.32 (the year forms `YYYY`, `+YYYYYY`, `-YYYYYY`; the date
  forms `YYYY`, `YYYY-MM`, `YYYY-MM-DD`; the time forms `THH:mm`, `THH:mm:ss`, `THH:mm:ss.sss`; the zone `Z`, `+HH:mm`,
  `-HH:mm`). Every such text is one of a fixed table of patterns, so the reader is a match against the pattern and an
  extraction of the fields at their positions. Blank input yields NaN. Other text is the runtime refusal `js.refused.date-parse-non-iso`
  (D20: refused by name, never read by a legacy parser). An ISO text whose fields are out of range is NaN.
* The formatters (`toISOString`, `toString`, `toUTCString`) follow V8's output for the years they name; `toISOString` of an
  invalid date is the thrown `RangeError` `Invalid time value`.

Refused by name: a Date of a year outside 0 to 9999 under `toString` and `toUTCString` (`js.refused.date-year-format`); a
`Date` constructed without arguments reads the host clock (`js.refused.date-clock`, D18: a host-relative input, not
modelled here); a method that mutates a Date other than a temporary (`js.refused.date-mutation`, in the translation).
-/
namespace TypeScriptPlugin.JsDate

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap

/-! ### Builders -/

def fTy : Ty := .f64
def fi (n : Int) : B := fofIntB (il n)
def flt (x : Float) : B := fl x.toBits
def finB (x : B) : B :=
  band (bnot (fnanB x)) (fcmpB .lt (primB (.fUn .abs .f64) [x]) (fl 0x7FF0000000000000))
def maxTime : B := flt 8640000000000000.0
def absF (x : B) : B := primB (.fUn .abs .f64) [x]
def dayMs : Int := 86400000

/-- The value of a Date: `js.Value.date` (constructor 19) over its time value. -/
def dateVB (t : B) : B := conB valueId 19 [t]

/-! ### Calendar arithmetic on exact integers (days from the epoch) -/

/-- The civil date of day number `z` (days from 1970-01-01): the year, the month (1 to 12) and the day (1 to 31), given to
`k`. Hinnant's `civil_from_days`, with `/` and `%` the floor division and modulus of the integers. -/
def civilParts (z : B) (k : B → B → B → B) : B :=
  letB (iadd z (il 719468)) fun zz =>
  letB (idiv zz (il 146097)) fun era =>
  letB (isub zz (imul era (il 146097))) fun doe =>
  letB (idiv (isub (iadd (isub doe (idiv doe (il 1460))) (idiv doe (il 36524))) (idiv doe (il 146096))) (il 365)) fun yoe =>
  letB (iadd yoe (imul era (il 400))) fun y0 =>
  letB (isub doe (isub (iadd (imul yoe (il 365)) (idiv yoe (il 4))) (idiv yoe (il 100)))) fun doy =>
  letB (idiv (iadd (imul doy (il 5)) (il 2)) (il 153)) fun mp =>
  letB (iteB (ilt mp (il 10)) (iadd mp (il 3)) (isub mp (il 9))) fun m1 =>
  letB (iadd (isub doy (idiv (iadd (imul mp (il 153)) (il 2)) (il 5))) (il 1)) fun d =>
  letB (iteB (ile m1 (il 2)) (iadd y0 (il 1)) y0) fun y =>
  k y m1 d

/-- Days from 1970-01-01 of the civil date `y`, `m1` (1 to 12), `d` (`days_from_civil`). -/
def daysFromCivil (y m1 d : B) : B :=
  letB (iteB (ile m1 (il 2)) (isub y (il 1)) y) fun yy =>
  letB (idiv yy (il 400)) fun era =>
  letB (isub yy (imul era (il 400))) fun yoe =>
  letB (iteB (ilt (il 2) m1) (isub m1 (il 3)) (iadd m1 (il 9))) fun mp =>
  letB (iadd (idiv (iadd (imul mp (il 153)) (il 2)) (il 5)) (isub d (il 1))) fun doy =>
  letB (iadd (isub (iadd (imul yoe (il 365)) (idiv yoe (il 4))) (idiv yoe (il 100))) doy) fun doe =>
  isub (iadd (imul era (il 146097)) doe) (il 719468)

/-- The fields of the time value `ti` (an integer of day and milliseconds): the year, the month (0 to 11), the date, the
weekday (0 Sunday), the hour, the minute, the second and the millisecond, given to `k`. -/
def decompose (ti : B) (k : B → B → B → B → B → B → B → B → B) : B :=
  letB (idiv ti (il dayMs)) fun day =>
  letB (imod ti (il dayMs)) fun msd =>
  civilParts day fun y m1 d =>
    letB (idiv msd (il 3600000)) fun h =>
    letB (imod (idiv msd (il 60000)) (il 60)) fun mi =>
    letB (imod (idiv msd (il 1000)) (il 60)) fun s =>
    letB (imod msd (il 1000)) fun ms =>
    letB (imod (iadd day (il 4)) (il 7)) fun wd =>
    k y (isub m1 (il 1)) d wd h mi s ms

/-! ### TimeClip, MakeTime, MakeDay, MakeDate -/

/-- TimeClip (21.4.1.31): NaN when not finite or beyond 8.64e15, else the integer (`+0` for `-0`). -/
def clipB (t : B) : B :=
  iteB (bor (bnot (finB t)) (fcmpB .lt maxTime (absF t))) fNaNB (fofIntB (ftoIntB t))

/-- MakeDay (21.4.1.28): exact integers, with V8's argument bounds. -/
def makeDayB (yf mf df : B) : B :=
  iteB (bnot (band (finB yf) (band (finB mf) (finB df)))) fNaNB
    (letB (ftoIntB yf) fun yi =>
     letB (ftoIntB mf) fun mi =>
     letB (ftoIntB df) fun di =>
     iteB (bor (bor (ilt (il 1000000) yi) (ilt yi (il (-1000000))))
            (bor (ilt (il 10000000) mi) (ilt mi (il (-10000000)))))
       fNaNB
       (letB (iadd yi (idiv mi (il 12))) fun ym =>
        letB (imod mi (il 12)) fun mn =>
        fofIntB (iadd (daysFromCivil ym (iadd mn (il 1)) (il 1)) (isub di (il 1)))))

/-- MakeTime (21.4.1.27): the arithmetic in binary64, as written. -/
def makeTimeB (h mi s ms : B) : B :=
  iteB (bnot (band (band (finB h) (finB mi)) (band (finB s) (finB ms)))) fNaNB
    (letB (fofIntB (ftoIntB h)) fun hh =>
     letB (fofIntB (ftoIntB mi)) fun mm =>
     letB (fofIntB (ftoIntB s)) fun ss =>
     letB (fofIntB (ftoIntB ms)) fun mss =>
     fadd (fadd (fadd (fmul hh (fi 3600000)) (fmul mm (fi 60000))) (fmul ss (fi 1000))) mss)

/-- MakeDate (21.4.1.29): `day × msPerDay + time`; a non-finite result is NaN after TimeClip. -/
def makeDateB (day time : B) : B := fadd (fmul day (fi dayMs)) time

/-- The time value of seven components, with the year already mapped: TimeClip of MakeDate of MakeDay and MakeTime. -/
def build7B (y m d h mi s ms : B) : B :=
  clipB (makeDateB (makeDayB y m d) (makeTimeB h mi s ms))

/-- The two-digit year mapping of the constructor and `Date.UTC` (21.4.2.1): 0 to 99 is 1900 to 1999. -/
def yearMapB (y : B) : B :=
  -- a NaN or infinite year is not mapped (ToIntegerOrInfinity of an infinity is itself, outside 0 to 99): MakeDay gives NaN
  iteB (bnot (finB y)) y
    (letB (ftoIntB y) fun yi =>
     iteB (band (ile (il 0) yi) (ile yi (il 99))) (fadd (fi 1900) (fofIntB yi)) y)

/-! ### Reading a Date and the getters -/

/-- The time value of a receiver: a Date, else a named runtime refusal. -/
def unwrapDef : DefDecl :=
  def1 vTy fTy fun v => valueCase v [(19, 1, fun fs => fst fs)] (failB fTy "js.refused.date-receiver")

/-- A getter of the time value `t`: NaN for an invalid date, else `f` of the integer time. -/
def getterDef (f : B → B) : DefDecl :=
  def1 fTy fTy fun t => iteB (fnanB t) fNaNB (letB (ftoIntB t) fun ti => fofIntB (f ti))

/-- The getters decompose the time by `decompose`; `k` picks the component. -/
def decompGetter (pick : B → B → B → B → B → B → B → B → B) : DefDecl :=
  getterDef fun ti => decompose ti fun y mo d wd h mi s ms => pick y mo d wd h mi s ms

/-- The base time of `setFullYear` (21.4.4.21): `+0` for an invalid date, else the date itself. -/
def baseDef : DefDecl := def1 fTy fTy fun t => iteB (fnanB t) (fi 0) t

/-- The time value as a Date value: the constructor's one-argument form (21.4.2.1): a Date keeps its time, a string is
parsed, any other value is `ToNumber` then TimeClip. -/
def fromValueDef : DefDecl :=
  def1 vTy vTy fun v =>
    valueCase v
      [ (19, 1, fun fs => dateVB (fst fs)),
        (4, 1, fun fs => dateVB (call1 "js.date.parseIso" (fst fs))) ]
      (dateVB (clipB (call1 "js.lib.toNumber" v)))

/-- `Date.parse(v)` (21.4.3.2): the time value of the string `ToString(v)`, parsed by `js.date.parseIso`. -/
def parseValueDef : DefDecl :=
  def1 vTy fTy fun v => call1 "js.date.parseIso" (call1 "js.lib.toStr" v)

/-! ### ISO date-time strings (21.4.1.32) -/

/-- A token of an ISO pattern: a digit (`100`, `d`) or a literal character by its code. -/
def digitTok : Nat := 100

/-- The ISO form of a text: the year (0 four digits, 1 `+` six digits, 2 `-` six digits), the date (0 `YYYY`, 1 `YYYY-MM`,
2 `YYYY-MM-DD`), the time (0 none, 1 `THH:mm`, 2 `THH:mm:ss`, 3 `THH:mm:ss.sss`) and the zone (0 none, 1 `Z`, 2 `+HH:mm`,
3 `-HH:mm`). -/
structure IsoForm where
  year : Nat
  date : Nat
  time : Nat
  zone : Nat

/-- The pattern of a form as code units: `d` for a digit, else the character itself. -/
def IsoForm.pattern (f : IsoForm) : List Nat :=
  let yr := if f.year == 0 then [digitTok, digitTok, digitTok, digitTok]
    else (if f.year == 1 then 43 else 45) :: List.replicate 6 digitTok
  let dt := match f.date with
    | 0 => []
    | 1 => [45, digitTok, digitTok]
    | _ => [45, digitTok, digitTok, 45, digitTok, digitTok]
  let tm := match f.time with
    | 0 => []
    | 1 => [84, digitTok, digitTok, 58, digitTok, digitTok]
    | 2 => [84, digitTok, digitTok, 58, digitTok, digitTok, 58, digitTok, digitTok]
    | _ => [84, digitTok, digitTok, 58, digitTok, digitTok, 58, digitTok, digitTok, 46, digitTok, digitTok, digitTok]
  let zn := match f.zone with
    | 0 => []
    | 1 => [90]
    | 2 => [43, digitTok, digitTok, 58, digitTok, digitTok]
    | _ => [45, digitTok, digitTok, 58, digitTok, digitTok]
  yr ++ dt ++ tm ++ zn

/-- Every form of ECMA-262 21.4.1.32 that the model reads: the zone and the time only where the grammar allows them. -/
def isoForms : List IsoForm :=
  [0, 1, 2].flatMap fun y => [0, 1, 2].flatMap fun dt =>
    [IsoForm.mk y dt 0 0] ++ [1, 2, 3].flatMap fun tm => [0, 1, 2, 3].map fun zn => IsoForm.mk y dt tm zn

/-- A bytes literal of code units (UTF-16LE), as `JsNumStr.strLit` builds them. -/
def codesB (cs : List Nat) : B :=
  litB (.bytes (JsNum.unitsLE (cs.map fun c => UInt16.ofNat c).toArray))

/-- The digits of `n` at unit positions `pos` ... (most significant first), as an integer. -/
def digitsAt (s : B) (pos n : Nat) : B :=
  (List.range n).foldl (fun (acc : B) (k : Nat) => iadd (imul acc (il 10)) (isub (uget s (il ((pos + k : Nat) : Int))) (il 48))) (il 0)

/-- A text matches a pattern: equal lengths, and each unit a digit where the pattern has `d`, else the same unit. -/
def matchPatDef : DefDecl :=
  defN [.bytes, .bytes, .int] .bool (fun
    | [s, p, i] =>
      iteB (ile (ulen p) i) bTrue
        (letB (uget p i) fun pc =>
         letB (uget s i) fun sc =>
         band (iteB (ieq pc (il (Int.ofNat digitTok)))
                 (band (ile (il 48) sc) (ile sc (il 57)))
                 (ieq pc sc))
           (callN "js.date.matchPat" [s, p, iadd i (il 1)]))
    | _ => failB .bool "js.refused.internal-arity")

/-- Whether `s` (the units of a text) matches the pattern `p`. -/
def matchIsoB (s p : B) : B :=
  iteB (ieq (ulen s) (ulen p)) (callN "js.date.matchPat" [s, p, il 0]) bFalse

/-- The value of a text fitting a form, from its fields (`isoFinish`): the year (signed), the month, the date, the hour,
the minute, the second, the millisecond, the zone in minutes east of UTC, and whether the year sign is `-`. The date
and time fields of a form that has none are their defaults (January 1, midnight). -/
def isoFinishDef : DefDecl :=
  defN [.int, .int, .int, .int, .int, .int, .int, .int, .bool] fTy (fun
    | [y, mo, d, h, mi, s, ms, zm, neg] =>
      iteB (bor (band neg (ieq y (il 0))) (bor (bor (ilt mo (il 1)) (ilt (il 12) mo)) (bor (ilt d (il 1)) (ilt (il 31) d))))
        fNaNB
        (iteB (bor (ilt (il 24) h) (bor (ilt (il 59) mi) (ilt (il 59) s)))
          fNaNB
          (iteB (band (ieq h (il 24)) (bor (bnot (ieq mi (il 0))) (bor (bnot (ieq s (il 0))) (bnot (ieq ms (il 0))))))
            fNaNB
            (letB (iadd (imul (daysFromCivil y mo d) (il dayMs))
                    (iadd (iadd (imul h (il 3600000)) (imul mi (il 60000))) (iadd (imul s (il 1000)) ms))) fun t0 =>
             letB (isub t0 (imul zm (il 60000))) fun t =>
             iteB (bor (ilt (il 8640000000000000) t) (ilt t (il (-8640000000000000)))) fNaNB
               (fofIntB t))))
    | _ => failB fTy "js.refused.internal-arity")

/-- The ISO reader: the pattern of each form, matched against the text; the fields of the matching form go to
`isoFinish`. A blank string has no date components and is invalid. Other non-ISO forms are refused (D20). -/
def parseIsoDef : DefDecl :=
  def1 .bytes fTy fun s =>
    (isoForms.reverse.foldl (fun (rest : B) (f : IsoForm) =>
        let p := f.pattern
        -- the positions of the fields, from the form's layout
        let yStart := if f.year == 0 then 0 else 1
        let yDigits := if f.year == 0 then 4 else 6
        let yEnd := yStart + yDigits
        let monthPos := yEnd + 1
        let dayPos := yEnd + 4
        let dateEnd := yEnd + (match f.date with | 0 => 0 | 1 => 3 | _ => 6)
        let tPos := dateEnd + 1
        let tOff := tPos
        let year0 := digitsAt s yStart yDigits
        let year := if f.year == 2 then isub (il 0) year0 else year0
        let month := if f.date ≥ 1 then digitsAt s monthPos 2 else il 1
        let day := if f.date ≥ 2 then digitsAt s dayPos 2 else il 1
        let hour := if f.time ≥ 1 then digitsAt s (tOff) 2 else il 0
        let minute := if f.time ≥ 1 then digitsAt s (tOff + 3) 2 else il 0
        let second := if f.time ≥ 2 then digitsAt s (tOff + 6) 2 else il 0
        let msec := if f.time ≥ 3 then digitsAt s (tOff + 9) 3 else il 0
        -- the zone starts after the time
        let zoneStart := dateEnd + (match f.time with | 0 => 0 | 1 => 6 | 2 => 9 | _ => 13)
        let zoneMin :=
          match f.zone with
          | 0 | 1 => il 0
          | 2 => iadd (imul (digitsAt s (zoneStart + 1) 2) (il 60)) (digitsAt s (zoneStart + 4) 2)
          | _ => isub (il 0) (iadd (imul (digitsAt s (zoneStart + 1) 2) (il 60)) (digitsAt s (zoneStart + 4) 2))
        iteB (matchIsoB s (codesB p))
          (callN "js.date.isoFinish"
            [year, month, day, hour, minute, second, msec, zoneMin, litB (.bool (f.year == 2))])
          rest)
      (iteB (ieq (ulen (call1 "js.lib.trim" s)) (il 0)) fNaNB
        (failB fTy "js.refused.date-parse-non-iso")))

/-! ### Formatting (V8's output) -/

/-- The concatenation of a list of byte strings. -/
def catB (xs : List B) : B := xs.foldl bcat emptyBytes

/-- `n` (an integer) as `w` decimal digits, most significant first; `n` is non-negative and below `10^w`. -/
def padB (n : B) (w : Nat) : B :=
  letB n fun v =>
    (List.range w).reverse.foldl
      (fun acc k => bcat acc (unitStr (iadd (il 48) (imod (idiv v (il ((10 : Int) ^ k))) (il 10))))) emptyBytes

/-- The three-letter name `i` (0 to 6 for weekdays, 0 to 11 for months) of a table of concatenated names. -/
def nameAt (table : String) (i : B) : B := usub (strLit table) (imul i (il 3)) (il 3)

/-- The year as `toISOString` prints it: four digits from 0000 to 9999, else a sign and six digits. -/
def isoYear (y : B) : B :=
  letB y fun yv =>
    iteB (band (ile (il 0) yv) (ile yv (il 9999))) (padB yv 4)
      (letB (iteB (ilt yv (il 0)) (isub (il 0) yv) yv) fun ab =>
        bcat (iteB (ilt yv (il 0)) (strLit "-") (strLit "+")) (padB ab 6))

/-- `toISOString` of a valid time value (the caller checks NaN). -/
def isoBytes (t : B) : B :=
  decompose (ftoIntB t) fun y mo d _ h mi s ms =>
    catB [isoYear y, strLit "-", padB (iadd mo (il 1)) 2, strLit "-", padB d 2, strLit "T", padB h 2, strLit ":",
      padB mi 2, strLit ":", padB s 2, strLit ".", padB ms 3, strLit "Z"]

/-- `toISOString` of a Date: a thrown `RangeError` for an invalid date. -/
def toISOStringDef : DefDecl :=
  def1 fTy vTy fun t =>
    iteB (fnanB t) (throwVB (errVB (strLit "RangeError") (strLit "Invalid time value")))
      (strVB (isoBytes t))

/-- The year of the V8 text forms: four digits; a year outside 0 to 9999 is refused by name. -/
def textYear (y : B) (k : B → B) : B :=
  iteB (band (ile (il 0) y) (ile y (il 9999))) (k (padB y 4)) (failB .bytes "js.refused.date-year-format")

/-- `toString` (`Thu Jan 01 1970 00:00:00 GMT+0000 (Coordinated Universal Time)`); `Invalid Date` for an invalid date. -/
def toStringDef : DefDecl :=
  def1 fTy .bytes fun t =>
    iteB (fnanB t) (strLit "Invalid Date")
      (decompose (ftoIntB t) fun y mo d wd h mi s _ =>
        textYear y fun yt =>
          catB [nameAt "SunMonTueWedThuFriSat" wd, strLit " ", nameAt "JanFebMarAprMayJunJulAugSepOctNovDec" mo,
            strLit " ", padB d 2, strLit " ", yt, strLit " ", padB h 2, strLit ":", padB mi 2, strLit ":", padB s 2,
            strLit " GMT+0000 (Coordinated Universal Time)"])

/-- `toUTCString` (`Thu, 01 Jan 1970 00:00:00 GMT`); `Invalid Date` for an invalid date. -/
def toUTCStringDef : DefDecl :=
  def1 fTy .bytes fun t =>
    iteB (fnanB t) (strLit "Invalid Date")
      (decompose (ftoIntB t) fun y mo d wd h mi s _ =>
        textYear y fun yt =>
          catB [nameAt "SunMonTueWedThuFriSat" wd, strLit ", ", padB d 2, strLit " ",
            nameAt "JanFebMarAprMayJunJulAugSepOctNovDec" mo, strLit " ", yt, strLit " ", padB h 2, strLit ":",
            padB mi 2, strLit ":", padB s 2, strLit " GMT"])

/-- `toString()` of a value: the Date text of a Date, else the value's own string form (`js.lib.toStringV`). -/
def toStringOrDef : DefDecl :=
  def1 vTy .bytes fun v =>
    valueCase v [(19, 1, fun fs => call1 "js.date.toString" (fst fs))] (call1 "js.lib.toStringV" v)

/-! ### The definitions -/

/-- Seven binary64 components, as `build7B` takes them. -/
def sevenDef (body : List B → B) : DefDecl := defN (List.replicate 7 fTy) fTy (fun xs =>
  if xs.length == 7 then body xs else failB fTy "js.refused.internal-arity")

def defs : List (DefId × DefDecl) :=
  [ ("js.date.unwrap", unwrapDef),
    ("js.date.clip", def1 fTy fTy clipB),
    ("js.date.build7", sevenDef fun xs => build7B (xs.getD 0 fNaNB) (xs.getD 1 fNaNB) (xs.getD 2 fNaNB)
      (xs.getD 3 fNaNB) (xs.getD 4 fNaNB) (xs.getD 5 fNaNB) (xs.getD 6 fNaNB)),
    ("js.date.ctor7", sevenDef fun xs => build7B (yearMapB (xs.getD 0 fNaNB)) (xs.getD 1 fNaNB) (xs.getD 2 fNaNB)
      (xs.getD 3 fNaNB) (xs.getD 4 fNaNB) (xs.getD 5 fNaNB) (xs.getD 6 fNaNB)),
    ("js.date.base", baseDef),
    ("js.date.fromValue", fromValueDef),
    ("js.date.parseValue", parseValueDef),
    ("js.date.parseIso", parseIsoDef),
    ("js.date.isoFinish", isoFinishDef),
    ("js.date.matchPat", matchPatDef),
    ("js.date.getYear", decompGetter fun y _ _ _ _ _ _ _ => y),
    ("js.date.getMonth", decompGetter fun _ mo _ _ _ _ _ _ => mo),
    ("js.date.getDate", decompGetter fun _ _ d _ _ _ _ _ => d),
    ("js.date.getDay", decompGetter fun _ _ _ wd _ _ _ _ => wd),
    ("js.date.getHours", decompGetter fun _ _ _ _ h _ _ _ => h),
    ("js.date.getMinutes", decompGetter fun _ _ _ _ _ mi _ _ => mi),
    ("js.date.getSeconds", decompGetter fun _ _ _ _ _ _ s _ => s),
    ("js.date.getMilliseconds", decompGetter fun _ _ _ _ _ _ _ ms => ms),
    ("js.date.getTimezoneOffset", def1 fTy fTy fun t => iteB (fnanB t) fNaNB (fi 0)),
    ("js.date.toISOString", toISOStringDef),
    ("js.date.toString", toStringDef),
    ("js.date.toStringOr", toStringOrDef),
    ("js.date.toUTCString", toUTCStringDef) ]

end TypeScriptPlugin.JsDate
