import Std.Data.HashMap
/-!
# Declaration and member lookups for one immutable program

Adapters supply local identities, declaration kinds and ownership edges.
Names need not be unique. Keep every declaration in traversal order, and
key membership by owner identity so merging names is a caller decision.
These derived tables carry no authority and are rebuilt for a new program.
-/
namespace Noema.Query

structure SemanticIndex where
  byName : Std.HashMap (String × String) (Array Nat) := {}
  bySymbol : Std.HashMap Nat (Array Nat) := {}
  members : Std.HashMap (Nat × String × String) (Array Nat) := {}
  /-- The binding selected by the adapter at a source location, last insert wins. -/
  byLocation : Std.HashMap (Nat × Nat) Nat := {}

namespace SemanticIndex

private def append [BEq α] [Hashable α] (m : Std.HashMap α (Array Nat)) (key : α) (id : Nat) :=
  m.alter key fun entries => some ((entries.getD #[]).push id)

def declare (ix : SemanticIndex) (id : Nat) (kind name : String) (symbol : Nat) : SemanticIndex :=
  { ix with byName := append ix.byName (kind, name) id, bySymbol := append ix.bySymbol symbol id }

def bindAt (ix : SemanticIndex) (file pos id : Nat) : SemanticIndex :=
  { ix with byLocation := ix.byLocation.insert (file, pos) id }

def addMember (ix : SemanticIndex) (owner : Nat) (kind name : String) (id : Nat) : SemanticIndex :=
  { ix with members := append ix.members (owner, kind, name) id }

def named (ix : SemanticIndex) (kind name : String) : Array Nat :=
  ix.byName.getD (kind, name) #[]

def declarations (ix : SemanticIndex) (symbol : Nat) : Array Nat :=
  ix.bySymbol.getD symbol #[]

def membersOf (ix : SemanticIndex) (owner : Nat) (kind name : String) : Array Nat :=
  ix.members.getD (owner, kind, name) #[]

def hasMember (ix : SemanticIndex) (ownerKind ownerName kind name : String) : Bool :=
  (ix.named ownerKind ownerName).any fun owner => ix.members.contains (owner, kind, name)

end SemanticIndex
end Noema.Query
