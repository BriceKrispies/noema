# Kernel proposal: polymorphic cells (WG-6441)

## What is missing

The Rust translation keeps non-Freeze values (`Cell`, `RefCell`, `Mutex`, atomics, `OnceCell`) in an explicit heap of
typed cells: one array per concrete content type, since the kernel has no way to hold values of different types in one
store. A cell whose content type mentions a type parameter of the enclosing generic function (`RefCell<T>` inside
`fn f<T>(..)`) cannot be given a heap array, because the heap's declaration is made for closed types. The kernel has
neither existential types (`exists T. ...`, to pack a value with its type) nor a typed dynamic value (a tagged sum over
all types, with a checked unpack), and no polymorphic definition can quantify over the heap's fields.

## Evidence

Refusal `type:cell-generic`: 30 occurrences in 5 bodies of 47,930 (0.01%), of 1,937 refused bodies. Nothing else in the
workspace needs it. The need would grow with the standard-library models (`Rc<RefCell<T>>` in generic containers).

## Options

1. **Monomorphise at the translation.** Translate each generic cell body once per closed instantiation found in the
   workspace. No kernel change; the cost is code growth and an instantiation analysis. Fails for bodies reached only
   through unresolved generics.
2. **Heap indexed by type.** Make the heap a polymorphic record `heap[T]` per instantiation and thread one per type
   parameter. No kernel change; every generic function gains extra parameters, and the model changes shape.
3. **Existential types in the kernel.** `pack`/`unpack` with a type witness, so one heap array holds `exists T. T`.
   Smallest change to the translation, but the checker, evaluator and proofs all grow a binder for types.
4. **A typed dynamic cell.** A kernel value `dyn(ty, value)` with a checked downcast. Cheaper than option 3 and
   enough for cells, weaker for proofs (the check moves to run time).

## Recommendation

Option 1 now, because it needs no kernel change and covers the 5 bodies from closed instantiations. Revisit option 3
only if the models make generic cells common; it is a one-way change to the kernel's type system and belongs to the
owner.
