/-!
# Named refusals (WG-6441)

A construct the rules do not cover is a refusal, never an approximation.  A refusal has a fixed name (the key of the
coverage census) and a detail that locates it (the item, the type, the callee).  The names are the closed list
`Refusal.names`; `docs/design/rust-translation.md` says what each one means and what would close it.
-/
namespace RustTranslate

structure Refusal where
  name : String
  detail : String := ""
  deriving Inhabited

abbrev Tr (α : Type) := Except Refusal α

def refuse (name : String) (detail : String := "") : Tr α := .error ⟨name, detail⟩

/-- Every refusal name the rules can give.  The census prints a count for each name that occurs; a name outside this
list is a bug in the rules (`Refusal.known`). -/
def Refusal.names : List String :=
  [ -- types
    "type:f16-f128", "type:foreign", "type:pattern", "type:raw-pointer", "type:dyn", "type:coroutine",
    "type:assoc-projection", "type:unbound", "type:unsafe-binder", "type:union", "type:fn-item-std",
    "type:ref-to-interior-mutable", "type:too-deep",
    "type:closure-fnmut", "type:mut-reference", "call:instantiation-interior-mutable", "item:static", "type:fn-pointer-variadic", "type:std-adt-shape",
    -- places
    "place:deref-raw-pointer", "place:deref-box", "place:deref-non-reference", "place:subslice",
    "place:opaque-cast", "place:unsafe-binder", "place:std-field", "place:index-unsupported",
    "place:mut-reference-alias",
    -- rvalues
    "rvalue:mut-borrow", "rvalue:raw-pointer", "rvalue:thread-local", "rvalue:cast-ptr-to-ptr",
    "rvalue:cast-expose-provenance", "rvalue:cast-fn-ptr-to-ptr", "rvalue:cast-transmute",
    "rvalue:cast-array-to-pointer", "rvalue:cast-unsize-dyn", "rvalue:cast-mut-to-const", "rvalue:heap-fn-pointer",
    "rvalue:float-rem", "rvalue:offset", "rvalue:ptr-compare", "rvalue:ptr-metadata", "rvalue:union",
    "rvalue:coroutine", "rvalue:unsafe-binder", "rvalue:repeat-length",
    "rvalue:discriminant-shape", "rvalue:binary-type", "rvalue:unary-type", "rvalue:cast-type",
    "rvalue:borrow-interior-mutable", "rvalue:closure-env",
    "rvalue:ub-checks-unrecorded", "rvalue:contract-checks-unrecorded",
    -- constants
    "const:indirect", "const:pointer", "const:promoted", "const:generic-param", "const:unevaluated-type",
    "const:slice-type", "const:invalid-utf8", "const:scalar-type", "const:zero-sized-type", "const:fn-item-std-value",
    "const:float-width", "const:bad-char",
    -- statements
    "stmt:copy-nonoverlapping", "stmt:set-discriminant",
    -- terminators
    "term:tail-call", "term:coroutine", "term:inline-asm", "term:drop-impl",
    "term:switch-type",
    -- calls
    "call:virtual", "call:generic-unresolved", "call:unknown-callee", "call:effect-item", "call:foreign",
    "call:intrinsic", "call:shim", "call:closure-shape",
    "call:mut-reference-argument", "call:typenum-length",
    -- items
    "call:cell-operation", "call:fnmut-adapter", "call:fnmut-argument", "call:heap-closure-argument",
    "call:heap-unthreaded", "call:heap-iterator-in-out", "call:closure-escapes", "call:returned-reference", "type:cell-generic", "type:adt-refused", "item:const-heap", "item:unbound-local",
    "item:no-signature", "item:coroutine-body", "item:local-type",
    "item:liveness", "item:closure-kind"
  ]

def Refusal.known (r : Refusal) : Bool := Refusal.names.contains r.name

end RustTranslate
