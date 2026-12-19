/-!
# The `noema-lang` command table (WG-6771)

One row per command and one per flag.  `langUsage` in `NoemaShell/LangMain.lean` is built from `commands`, and the
generated command list of the documents comes from both tables.  `noema-docs` checks that every command the dispatcher
in `LangMain.lean` matches and every flag its argument parser matches is in these tables, and the reverse.
-/
namespace NoemaShell.LangCli

/-- A command: its name, its usage text after the name, and what it does. -/
structure Cmd where
  name : String
  usage : String
  does : String

def commands : List Cmd := [
  ⟨"print", "--db DB [--out FILE]", "the head snapshot of a store as Tier 0 clauses"⟩,
  ⟨"parse", "--in FILE", "read a Tier 0 text: counts per kind and the snapshot id, or `line:col: reason`"⟩,
  ⟨"roundtrip", "--db DB [--out FILE]", "print a store, read it back, compare every object and id"⟩,
  ⟨"check", "--in FILE [--db DB]", "read a Tier 1 file, its holes and gates; with `--db` also the kernel check"⟩,
  ⟨"fmt", "--in FILE [--out FILE] [--db DB] [--tier0]", "the canonical Tier 1 text (`--tier0`: the Tier 0 normal form)"⟩,
  ⟨"commit", "--in FILE --db DB --author A [--message M] [--authorize ID]...", "commit a file as one transaction"⟩,
  ⟨"commit", "--batch LIST --db DB --author A [--authorize ID]...", "commit every file named in LIST, loading the store once"⟩,
  ⟨"show", "--db DB --prefix P [--home H] [--out FILE]", "stored objects as Tier 1 text"⟩,
  ⟨"gates", "--db DB", "the Datalog gate audit of the whole store"⟩,
  ⟨"holes", "--db DB --root ID...", "refuse (exit 1) when a hole or refusal is reachable from a root"⟩,
  ⟨"eval", "--in FILE [--db DB] --root ID... [--fuel N]", "read a file against the store and run each root definition, of type `unit -> T`, on the reference machine: `ID = value`; exit 1 when one fails, gets stuck or runs out of fuel"⟩,
  ⟨"std", "[--out FILE]", "the standard library as Tier 1 text, checked to read back to the same objects"⟩]

/-- A flag, its argument placeholder (empty: none), and its meaning. -/
structure Flag where
  flag : String
  arg : String
  does : String

def flags : List Flag := [
  ⟨"--db", "DB", "the store (a SQLite file)"⟩,
  ⟨"--in", "FILE", "the input text"⟩,
  ⟨"--out", "FILE", "write the output here, not to standard output"⟩,
  ⟨"--author", "A", "the author of a commit"⟩,
  ⟨"--message", "M", "the commit message"⟩,
  ⟨"--authorize", "ID", "an object id whose change the commit authorizes (repeatable)"⟩,
  ⟨"--tier0", "", "print Tier 0 clauses"⟩,
  ⟨"--prefix", "P", "the object-id prefix to show"⟩,
  ⟨"--home", "H", "the module prefix `$x` is printed against"⟩,
  ⟨"--root", "ID", "a root definition for the emission check (repeatable)"⟩,
  ⟨"--batch", "LIST", "a file listing one input file a line"⟩,
  ⟨"--fuel", "N", "the step budget of `eval` (default 10000000)"⟩]

/-- The usage line. -/
def usage : String :=
  "usage: noema-lang " ++ " | ".intercalate (commands.map fun c => c.name ++ " " ++ c.usage)

end NoemaShell.LangCli
