"""Scoped threads and their synchronisation (WG-6544) against real threads.

Each case runs a small threaded program four times with the real std (`std::thread::scope` on operating-system
threads, so each run may interleave differently) and on the reference machine under four schedules (the sequential
one, all ones, and two seeded ones; `models/96_threads.nm`, `thr.run`).  The answer is the list of the four results, so
a case agrees only if every schedule of the model and every real run give the same result.

The programs cover the threaded constructs of nyn's pool (rho 51a5f328b):
  * `pool#wW cN`: `nyn_kernel::map_indexed` over `nyn::schedule::Pool` with W workers and N indices (the WorkCursor
    `fetch_add`, one `OnceLock` slot per index, the slots read back in order);
  * `scope_sum#n`: a scope that spawns n threads adding to an atomic counter, joins every handle and loads it;
  * `mutex#n,m`: n threads each locking a Mutex m times to increment it;
  * `tlocal#n`: n threads each reading a thread_local twice, initialised from an atomic counter (thread_number).
"""
import random
from core import raw, EXTRA_NM, EXTRA_RS

PS = '(Tuple2 u64 (array (OnceSt u64)))'
MS = '(Tuple2 u64 i64)'
TS = '(Tuple4 u32 (array (Tuple2 u64 u32)) u64 u64)'


def k(t, r='unit'):
    return f'(-> {r} (Thr {t} unit))'


EXTRA_NM.append(f'''
(def ex.cur () (Lens {PS} u64)
  (LensMk (lam ((s {PS})) (case s (T2 (c sl) c))) (lam ((s {PS}) (v u64)) (case s (T2 (c sl) (T2 v sl))))))
(def ex.slot () (-> int (Lens {PS} (OnceSt u64)))
  (lam ((i int)) (LensMk (lam ((s {PS})) (case s (T2 (c sl) (arr.get sl i))))
                         (lam ((s {PS}) (v (OnceSt u64))) (case s (T2 (c sl) (T2 c (arr.set sl i v))))))))
(def ex.task () (-> u64 u64 {k(PS)} (Thr {PS} unit))
  (lam ((count u64) (i u64) (k {k(PS)}))
    (if (< i count)
      (thr.get_or_init (ex.slot (u64.to_int i)) (lam ((k2 {k(PS, 'u64')})) (k2 (+ (* i i) 7u64))) (lam ((v u64)) (k ())))
      (k ()))))
(def ex.worker () (-> u64 {k(PS)} (Thr {PS} unit))
  (lam ((count u64) (k {k(PS)}))
    (thr.fetch_add (ex.cur) 1u64 () (lam ((i u64)) (if (< i count) (ex.task count i (lam ((u unit)) (ex.worker count k))) (k ()))))))
(def ex.spawn_all () (-> u64 u64 u64 {k(PS)} (Thr {PS} unit))
  (lam ((sid u64) (count u64) (n u64) (k {k(PS)}))
    (if (== n 0u64) (k ()) (thr.spawn sid (ex.worker count) (lam ((t u64)) (ex.spawn_all sid count (- n 1u64) k))))))
(def ex.seq () (-> u64 u64 {k(PS)} (Thr {PS} unit))
  (lam ((count u64) (i u64) (k {k(PS)}))
    (if (< i count) (ex.task count i (lam ((u unit)) (ex.seq count (+ i 1u64) k))) (k ()))))
(def ex.pool_run () (-> u64 u64 {k(PS)} (Thr {PS} unit))
  (lam ((workers u64) (count u64) (k {k(PS)}))
    (if (or (<= workers 1u64) (<= count 1u64)) (ex.seq count 0u64 k)
      (thr.scope (lam ((sid u64) (k2 {k(PS)})) (ex.spawn_all sid count (if (< workers count) workers count) k2)) k))))
(def ex.pool_map () (-> (array u64) u64 u64 (array (Option u64)))
  (lam ((sched (array u64)) (workers u64) (count u64))
    (case (thr.run_main sched (ex.pool_run workers count) (T2 0u64 (arr.make (u64.to_int count) (the (OnceSt u64) (OnceEmpty)))))
      (T2 (u s) (case s (T2 (c sl) (arr.map sl (lam ((o (OnceSt u64))) (thr.once_value o)))))))))

(def ex.idl () (Lens u64 u64) (LensMk (lam ((s u64)) s) (lam ((s u64) (v u64)) v)))
(def ex.spawn_adders () (-> u64 u64 u64 (array u64) (-> (array u64) (Thr u64 u64)) (Thr u64 u64))
  (lam ((sid u64) (n u64) (i u64) (hs (array u64)) (k (-> (array u64) (Thr u64 u64))))
    (if (< i n)
      (thr.spawn sid (lam ((k2 {k('u64')})) (thr.fetch_add (ex.idl) (+ i 1u64) () (lam ((old u64)) (k2 ()))))
        (lam ((t u64)) (ex.spawn_adders sid n (+ i 1u64) (arr.push hs t) k)))
      (k hs))))
(def ex.join_all () (-> (array u64) int (-> unit (Thr u64 u64)) (Thr u64 u64))
  (lam ((hs (array u64)) (j int) (k (-> unit (Thr u64 u64))))
    (if (int.le (arr.len hs) j) (k ()) (thr.join (arr.get hs j) (lam ((u unit)) (ex.join_all hs (+ j 1) k))))))
(def ex.scope_sum () (-> (array u64) u64 u64)
  (lam ((sched (array u64)) (n u64))
    (case (thr.scope_main sched
            (lam ((sid u64) (k (-> u64 (Thr u64 u64))))
              (ex.spawn_adders sid n 0u64 (arr.empty u64)
                (lam ((hs (array u64))) (ex.join_all hs 0 (lam ((u unit)) (thr.load (ex.idl) () k))))))
            0u64)
      (T2 (r s) r))))

(def ex.ml () (Lens {MS} {MS}) (LensMk (lam ((s {MS})) s) (lam ((s {MS}) (v {MS})) v)))
(def ex.incr () (-> u64 {k(MS)} (Thr {MS} unit))
  (lam ((m u64) (k {k(MS)}))
    (if (== m 0u64) (k ())
      (thr.lock (ex.ml) (lam ((u unit))
        (thr.guard_get (ex.ml) (lam ((v u64))
          (thr.guard_set (ex.ml) (+ v 1u64) (lam ((u2 unit))
            (thr.guard_drop (ex.ml) (lam ((u3 unit)) (ex.incr (- m 1u64) k))))))))))))
(def ex.spawn_incr () (-> u64 u64 u64 {k(MS)} (Thr {MS} unit))
  (lam ((sid u64) (n u64) (m u64) (k {k(MS)}))
    (if (== n 0u64) (k ()) (thr.spawn sid (ex.incr m) (lam ((t u64)) (ex.spawn_incr sid (- n 1u64) m k))))))
(def ex.mutex_count () (-> (array u64) u64 u64 u64)
  (lam ((sched (array u64)) (n u64) (m u64))
    (case (thr.scope_main sched (lam ((sid u64) (k {k(MS)})) (ex.spawn_incr sid n m k)) (T2 0u64 0i64))
      (T2 (u s) (case s (T2 (v f) v))))))

(def ex.tnext () (Lens {TS} u32)
  (LensMk (lam ((s {TS})) (case s (T4 (a b c d) a))) (lam ((s {TS}) (v u32)) (case s (T4 (a b c d) (T4 v b c d))))))
(def ex.ttbl () (Lens {TS} (array (Tuple2 u64 u32)))
  (LensMk (lam ((s {TS})) (case s (T4 (a b c d) b))) (lam ((s {TS}) (v (array (Tuple2 u64 u32)))) (case s (T4 (a b c d) (T4 a v c d))))))
(def ex.tsum () (Lens {TS} u64)
  (LensMk (lam ((s {TS})) (case s (T4 (a b c d) c))) (lam ((s {TS}) (v u64)) (case s (T4 (a b c d) (T4 a b v d))))))
(def ex.teqs () (Lens {TS} u64)
  (LensMk (lam ((s {TS})) (case s (T4 (a b c d) d))) (lam ((s {TS}) (v u64)) (case s (T4 (a b c d) (T4 a b c v))))))
(def ex.me () (-> (-> u32 (Thr {TS} unit)) (Thr {TS} unit))
  (lam ((k (-> u32 (Thr {TS} unit))))
    (thr.with_local (ex.ttbl) (lam ((ki (-> u32 (Thr {TS} unit)))) (thr.fetch_add_u32 (ex.tnext) 1u32 () ki))
      (lam ((a u32) (kf (-> u32 (Thr {TS} unit)))) (kf a)) k)))
(def ex.tthread () (-> {k(TS)} (Thr {TS} unit))
  (lam ((k {k(TS)}))
    (ex.me (lam ((a u32)) (ex.me (lam ((b u32))
      (thr.fetch_add (ex.tsum) (u64.of_int (u32.to_int a)) () (lam ((o1 u64))
        (thr.fetch_add (ex.teqs) (if (== a b) 1u64 0u64) () (lam ((o2 u64)) (k ())))))))))))
(def ex.spawn_t () (-> u64 u64 {k(TS)} (Thr {TS} unit))
  (lam ((sid u64) (n u64) (k {k(TS)}))
    (if (== n 0u64) (k ()) (thr.spawn sid ex.tthread (lam ((t u64)) (ex.spawn_t sid (- n 1u64) k))))))
(def ex.tl_sum () (-> (array u64) u64 (Tuple2 u64 u64))
  (lam ((sched (array u64)) (n u64))
    (case (thr.scope_main sched (lam ((sid u64) (k {k(TS)})) (ex.spawn_t sid n k)) (T4 0u32 (arr.empty (Tuple2 u64 u32)) 0u64 0u64))
      (T2 (u s) (case s (T4 (a b c d) (T2 c d)))))))
''')

EXTRA_RS.append('''
// nyn::schedule::Pool::run, nyn_kernel::WorkCursor and nyn_kernel::map_indexed (rho 51a5f328b), task i -> i*i + 7
fn pool_run(workers: usize, count: usize, task: &(dyn Fn(usize) + Sync)) {
    if workers <= 1 || count <= 1 {
        for index in 0..count { task(index); }
        return;
    }
    let workers = workers.min(count);
    let next = std::sync::atomic::AtomicUsize::new(0);
    let take = |count: usize| { let index = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed); (index < count).then_some(index) };
    std::thread::scope(|scope| {
        for _ in 0..workers {
            let take = &take;
            scope.spawn(move || { while let Some(index) = take(count) { task(index); } });
        }
    });
}
pub fn pool_map(workers: u64, count: u64) -> Vec<Option<u64>> {
    let count = count as usize;
    let slots: Vec<std::sync::OnceLock<u64>> = (0..count).map(|_| std::sync::OnceLock::new()).collect();
    pool_run(workers as usize, count, &|index| {
        slots.get(index).into_iter().for_each(|slot| { let _v: &u64 = slot.get_or_init(|| (index as u64) * (index as u64) + 7); });
    });
    slots.into_iter().map(std::sync::OnceLock::into_inner).collect()
}
pub fn scope_sum(n: u64) -> u64 {
    let c = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|s| {
        let hs: Vec<_> = (0..n).map(|i| { let c = &c; s.spawn(move || { c.fetch_add((i + 1) as usize, std::sync::atomic::Ordering::Relaxed); }) }).collect();
        for h in hs { h.join().unwrap(); }
        c.load(std::sync::atomic::Ordering::Relaxed) as u64
    })
}
pub fn mutex_count(n: u64, m: u64) -> u64 {
    let mx = std::sync::Mutex::new(0u64);
    std::thread::scope(|s| {
        for _ in 0..n { s.spawn(|| { for _ in 0..m { *mx.lock().unwrap() += 1; } }); }
    });
    mx.into_inner().unwrap()
}
pub fn tl_sum(n: u64) -> (u64, u64) {
    use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::Relaxed};
    thread_local! { static ME: std::cell::Cell<u32> = const { std::cell::Cell::new(u32::MAX) }; }
    let next = AtomicU32::new(0);
    let sum = AtomicU64::new(0);
    let eqs = AtomicU64::new(0);
    std::thread::scope(|s| {
        for _ in 0..n {
            s.spawn(|| {
                let get = || ME.with(|m| { if m.get() == u32::MAX { m.set(next.fetch_add(1, Relaxed)); } m.get() });
                let a = get();
                let b = get();
                sum.fetch_add(a as u64, Relaxed);
                eqs.fetch_add((a == b) as u64, Relaxed);
            });
        }
    });
    (sum.into_inner(), eqs.into_inner())
}
''')


def schedules():
    rng = random.Random(6544)
    a = [rng.randint(0, 7) for _ in range(600)]
    b = [rng.randint(0, 3) for _ in range(600)]
    return ['(arr.empty u64)', '(arr.lit u64 ' + ' '.join(['1u64'] * 600) + ')',
            '(arr.lit u64 ' + ' '.join(f'{x}u64' for x in a) + ')',
            '(arr.lit u64 ' + ' '.join(f'{x}u64' for x in b) + ')']


SCHEDS = schedules()


def four(nm_ty, call_nm, call_rs):
    nm = f'(arr.lit {nm_ty} ' + ' '.join(call_nm(s) for s in SCHEDS) + ')'
    rs = '{ vec![' + ', '.join([call_rs] * 4) + '] }'
    return nm, rs


for w in range(1, 5):
    for c in range(0, 9):
        nm, rs = four('(array (Option u64))', lambda s: f'(ex.pool_map {s} {w}u64 {c}u64)', f'pool_map({w}, {c})')
        raw(f'thread::pool#w{w}c{c}', nm, rs)
for n in [0, 1, 2, 3, 5]:
    nm, rs = four('u64', lambda s: f'(ex.scope_sum {s} {n}u64)', f'scope_sum({n})')
    raw(f'thread::scope_sum#{n}', nm, rs)
for n, m in [(1, 1), (2, 3), (3, 4), (4, 2)]:
    nm, rs = four('u64', lambda s: f'(ex.mutex_count {s} {n}u64 {m}u64)', f'mutex_count({n}, {m})')
    raw(f'thread::mutex#{n},{m}', nm, rs)
for n in [1, 2, 3, 4]:
    nm, rs = four('(Tuple2 u64 u64)', lambda s: f'(ex.tl_sum {s} {n}u64)', f'tl_sum({n})')
    raw(f'thread::tlocal#{n}', nm, rs)
