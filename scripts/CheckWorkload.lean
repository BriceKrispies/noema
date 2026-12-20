import Noema.Optimize.Workload

/-! Adversarial traces for workload selection. -/
open Noema Noema.Optimize.Workload

private def a : ObsVal := .lit (.int 1)
private def b : ObsVal := .lit (.int 2)
private def base : Trace := [(a, 6), (b, 4)]

#guard !(improves base base)
#guard !(improves base [(a, 1)])
#guard !(improves base [(a, 1), (b, 1), (a, 1)])
#guard !(improves base [(b, 1), (a, 1)])
#guard !(improves base [(a, 1), (b, 5)])
#guard !(improves base [(a, 1), (a, 1)])
#guard improves base [(a, 6), (b, 3)]
#guard (choose base [(1, base), (2, [(a, 1)])]).isNone
#guard (choose base [(1, [(a, 1), (b, 5)]), (2, [(a, 5), (b, 3)]),
    (3, [(a, 4), (b, 3)]), (4, [(a, 3), (b, 4)])]).map Prod.fst == some 3
#print axioms Noema.Optimize.Workload.choose_spec
