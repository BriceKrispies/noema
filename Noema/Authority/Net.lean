import Noema.Core.Syntax
/-!
# Authority: pure network destination model

A destination is parsed into a **canonical** `Host` and compared structurally.
No alternative spelling of an address can reach a rule, because the parser
rejects it:

* a host whose last label starts with a digit must be a canonical dotted-quad
  IPv4 literal: exactly four decimal fields, no leading zeros, no octal
  (`0177.0.0.1`), no hex (`0x7f.1`), no integer form (`2130706433`), no short
  form (`127.1`), no sign or underscore.  This is enforced by *round-tripping*:
  the parse is accepted only if rendering the parsed address gives back the
  input text (`parseHost_ipv4_canonical`);
* host names are ASCII letters, digits and `-` in dot-separated labels of at
  most 63 characters; they are lower-cased; IDNs must be given as punycode;
  a trailing dot is rejected;
* IPv6 is accepted only as a bracketed literal and kept as an exact lower-case
  text (`ipv6 text`); no IPv6 canonicalisation is attempted, so an alternative
  spelling of an IPv6 address simply fails to match the exact rule that names
  the other spelling (fail closed).

Loopback, private, link-local, multicast and every IPv6 destination are
*restricted*: wildcard rules (`suffix`, `anyPublic`) never match them; only an
`exact` rule naming that very destination does.
-/
namespace Noema.Authority

/-- A canonical destination host.  Names keep their labels **reversed**
(top-level label first) so that a domain suffix rule is a list prefix. -/
inductive Host where
  | name (rlabels : List String)
  | ipv4 (a b c d : UInt8)
  | ipv6 (text : String)
  deriving DecidableEq, Repr

def renderIPv4 (a b c d : UInt8) : String :=
  s!"{a.toNat}.{b.toNat}.{c.toNat}.{d.toNat}"

def Host.render : Host → String
  | .name rl => ".".intercalate rl.reverse
  | .ipv4 a b c d => renderIPv4 a b c d
  | .ipv6 t => "[" ++ t ++ "]"

/-- Strict dotted-quad parse; accepted only if it round-trips. -/
def parseIPv4 (t : String) : Option Host :=
  match t.splitOn "." with
  | [a, b, c, d] =>
    match a.toNat?, b.toNat?, c.toNat?, d.toNat? with
    | some a, some b, some c, some d =>
      if (Host.ipv4 (UInt8.ofNat a) (UInt8.ofNat b) (UInt8.ofNat c) (UInt8.ofNat d)).render == t
      then some (Host.ipv4 (UInt8.ofNat a) (UInt8.ofNat b) (UInt8.ofNat c) (UInt8.ofNat d))
      else none
    | _, _, _, _ => none
  | _ => none

theorem parseIPv4_canonical {t : String} {a b c d : UInt8}
    (h : parseIPv4 t = some (.ipv4 a b c d)) : renderIPv4 a b c d = t := by
  unfold parseIPv4 at h
  split at h
  · split at h
    · split at h
      · rename_i heq
        simp only [Option.some.injEq, Host.ipv4.injEq] at h
        obtain ⟨rfl, rfl, rfl, rfl⟩ := h
        simpa [Host.render] using heq
      · cases h
    · cases h
  · cases h

def parseNumeric (t : String) : Except String Host :=
  match parseIPv4 t with
  | some h => .ok h
  | none => .error "numeric host is not a canonical dotted-quad IPv4 literal"

theorem parseNumeric_canonical {t : String} {a b c d : UInt8}
    (h : parseNumeric t = .ok (.ipv4 a b c d)) : renderIPv4 a b c d = t := by
  unfold parseNumeric at h
  cases hp : parseIPv4 t with
  | none => simp [hp] at h
  | some x =>
    simp only [hp, Except.ok.injEq] at h
    subst h
    exact parseIPv4_canonical hp

def isLabelChar (c : Char) : Bool :=
  (decide ('a' ≤ c) && decide (c ≤ 'z')) || (decide ('0' ≤ c) && decide (c ≤ '9')) || c == '-'

def validLabel (l : String) : Bool :=
  let cs := l.toList
  !cs.isEmpty && decide (cs.length ≤ 63) && cs.all isLabelChar &&
    cs.head? != some '-' && cs.getLast? != some '-'

def isV6Char (c : Char) : Bool :=
  (decide ('0' ≤ c) && decide (c ≤ '9')) || (decide ('a' ≤ c) && decide (c ≤ 'f')) ||
  c == ':' || c == '.'

/-- Parse a destination host (any spelling) into its canonical form, or
reject it. -/
def parseHost (s : String) : Except String Host :=
  let t := s.toLower
  if t.isEmpty then .error "empty host"
  else if t.startsWith "[" then
    if t.endsWith "]" then
      let inner := ((t.drop 1).dropEnd 1).toString
      if inner.contains ':' && decide (inner.length ≤ 45) && inner.all isV6Char then
        .ok (.ipv6 inner)
      else .error "malformed IPv6 literal"
    else .error "malformed IPv6 literal"
  else
    let labels := t.splitOn "."
    match labels.getLast? with
    | none => .error "empty host"
    | some last =>
      if (last.toList.head?.any Char.isDigit) then
        parseNumeric t
      else if labels.all validLabel && decide (t.length ≤ 253) then .ok (.name labels.reverse)
      else .error "invalid host name"

/-- **No alternative IPv4 spelling is accepted**: an accepted IPv4 destination
is exactly the canonical rendering of its address. -/
theorem parseHost_ipv4_canonical {s : String} {a b c d : UInt8}
    (h : parseHost s = .ok (.ipv4 a b c d)) : renderIPv4 a b c d = s.toLower := by
  unfold parseHost at h
  simp only at h
  split at h
  · cases h
  · split at h
    · split at h
      · split at h
        · cases h
        · cases h
      · cases h
    · split at h
      · cases h
      · rename_i last hl
        split at h
        · exact parseNumeric_canonical h
        · split at h <;> cases h

/-- A TCP/UDP port: 1 to 65535. -/
def parsePort (p : Int) : Option Nat :=
  if 1 ≤ p ∧ p ≤ 65535 then some p.toNat else none

/-- Is the destination loopback, private, link-local, multicast, reserved,
IPv6, or a single-label / local-only name?  Wildcard rules never match these. -/
def Host.restricted : Host → Bool
  | .ipv4 a b c _ =>
      let a := a.toNat
      let b := b.toNat
      let c := c.toNat
      a == 0 || a == 10 || a == 127 || (a == 169 && b == 254) ||
      (a == 172 && decide (16 ≤ b) && decide (b ≤ 31)) || (a == 192 && b == 168) ||
      (a == 100 && decide (64 ≤ b) && decide (b ≤ 127)) ||
      (a == 192 && b == 0 && c == 0) || (a == 198 && (b == 18 || b == 19)) ||
      decide (224 ≤ a)
  | .ipv6 _ => true
  | .name rl =>
      decide (rl.length ≤ 1) ||
      (match rl.head? with
        | some t => t == "localhost" || t == "local" || t == "internal" ||
                    t == "localdomain" || t == "home" || t == "lan"
        | none => true)

/-- Destination rules. -/
inductive HostPat where
  /-- exactly this canonical destination (the only rule that can name a
  restricted destination) -/
  | exact (h : Host)
  /-- any name strictly below this domain (reversed labels); never restricted
  destinations -/
  | suffix (rlabels : List String)
  /-- any non-restricted destination -/
  | anyPublic
  deriving DecidableEq, Repr

def HostPat.admits : HostPat → Host → Bool
  | .exact a, h => decide (a = h)
  | .suffix s, h =>
      match h with
      | .name rl => decide (s <+: rl) && decide (s.length < rl.length) && !h.restricted
      | _ => false
  | .anyPublic, h => !h.restricted

/-- **A granted destination rule matches only its canonical destination.** -/
theorem exact_admits_only {a h : Host} (hm : (HostPat.exact a).admits h = true) : h = a := by
  simp [HostPat.admits] at hm
  exact hm.symm

/-- Wildcard rules never match a restricted destination (loopback, private
ranges, IPv6, local names). -/
theorem wildcard_not_restricted {p : HostPat} {h : Host} (hr : h.restricted = true)
    (hw : ∀ a, p ≠ .exact a) : p.admits h = false := by
  cases p with
  | exact a => exact absurd rfl (hw a)
  | anyPublic => simp [HostPat.admits, hr]
  | suffix s => cases h <;> simp_all [HostPat.admits]

theorem ipv6_restricted (t : String) : (Host.ipv6 t).restricted = true := rfl

/-- IPv6 destinations are only ever matched by an exact literal rule. -/
theorem ipv6_only_exact (t : String) {p : HostPat} (hw : ∀ a, p ≠ .exact a) :
    p.admits (.ipv6 t) = false :=
  wildcard_not_restricted (ipv6_restricted t) hw

/-- Loopback `127.x.y.z` is restricted. -/
theorem loopback_restricted (b c d : UInt8) : (Host.ipv4 127 b c d).restricted = true := by
  simp [Host.restricted]

/-- Intersection of two destination rules (the narrowest rule admitting only
what both admit); `none` when we cannot represent a common rule. -/
def HostPat.meet : HostPat → HostPat → Option HostPat
  | .exact a, q => if q.admits a then some (.exact a) else none
  | p, .exact b => if p.admits b then some (.exact b) else none
  | .anyPublic, .anyPublic => some .anyPublic
  | .anyPublic, .suffix s => some (.suffix s)
  | .suffix s, .anyPublic => some (.suffix s)
  | .suffix a, .suffix b =>
      if decide (a <+: b) then some (.suffix b)
      else if decide (b <+: a) then some (.suffix a) else none

/-- The meet admits only destinations admitted by both operands. -/
theorem HostPat.meet_sound {p q r : HostPat} {h : Host} (hm : p.meet q = some r)
    (hr : r.admits h = true) : p.admits h = true ∧ q.admits h = true := by
  cases p with
  | exact a =>
    simp only [HostPat.meet] at hm
    split at hm
    · rename_i hq
      simp only [Option.some.injEq] at hm
      subst hm
      have := exact_admits_only hr
      subst this
      exact ⟨hr, hq⟩
    · cases hm
  | anyPublic =>
    cases q with
    | exact b =>
      simp only [HostPat.meet] at hm
      split at hm
      · rename_i hp
        simp only [Option.some.injEq] at hm
        subst hm
        have := exact_admits_only hr
        subst this
        exact ⟨hp, hr⟩
      · cases hm
    | anyPublic =>
      simp only [HostPat.meet, Option.some.injEq] at hm
      subst hm
      exact ⟨hr, hr⟩
    | suffix s =>
      simp only [HostPat.meet, Option.some.injEq] at hm
      subst hm
      refine ⟨?_, hr⟩
      cases h <;> simp_all [HostPat.admits]
  | suffix a =>
    cases q with
    | exact b =>
      simp only [HostPat.meet] at hm
      split at hm
      · rename_i hp
        simp only [Option.some.injEq] at hm
        subst hm
        have := exact_admits_only hr
        subst this
        exact ⟨hp, hr⟩
      · cases hm
    | anyPublic =>
      simp only [HostPat.meet, Option.some.injEq] at hm
      subst hm
      refine ⟨hr, ?_⟩
      cases h <;> simp_all [HostPat.admits]
    | suffix b =>
      simp only [HostPat.meet] at hm
      split at hm
      · rename_i hab0
        have hab' := of_decide_eq_true hab0
        simp only [Option.some.injEq] at hm
        subst hm
        refine ⟨?_, hr⟩
        cases h with
        | name rl =>
          simp only [HostPat.admits, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hr ⊢
          obtain ⟨⟨h1, h2⟩, h3⟩ := hr
          refine ⟨⟨hab'.trans h1, ?_⟩, h3⟩
          have := hab'.length_le
          omega
        | ipv4 _ _ _ _ => simp [HostPat.admits] at hr
        | ipv6 _ => simp [HostPat.admits] at hr
      · split at hm
        · rename_i hba0
          have hba' := of_decide_eq_true hba0
          simp only [Option.some.injEq] at hm
          subst hm
          refine ⟨hr, ?_⟩
          cases h with
          | name rl =>
            simp only [HostPat.admits, Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hr ⊢
            obtain ⟨⟨h1, h2⟩, h3⟩ := hr
            refine ⟨⟨hba'.trans h1, ?_⟩, h3⟩
            have := hba'.length_le
            omega
          | ipv4 _ _ _ _ => simp [HostPat.admits] at hr
          | ipv6 _ => simp [HostPat.admits] at hr
        · cases hm

end Noema.Authority
