/*
 * The Nyn minimal runtime (spec §87): the contract between generated code and
 * the C shim that hosts it.
 *
 * This header is the *specification* of that contract. It is what a Nyn backend
 * must agree with, and it exists so the agreement is written down in one place
 * rather than inferred from the shim's source.
 *
 * Target: x86_64-pc-windows-gnu (MinGW-W64), Microsoft x64 calling convention.
 * Every entry point here uses the C convention (spec §80,
 * CallingConvention::Win64).
 *
 * ---------------------------------------------------------------------------
 * The Microsoft x64 ABI, in the five rules that govern this file
 * ---------------------------------------------------------------------------
 *
 * 1. Integer and pointer arguments go in RCX, RDX, R8, R9 — four, not six —
 *    and floating-point arguments in XMM0..XMM3. Argument N always occupies
 *    slot N: a float in position 2 takes XMM1 and leaves RDX unused. There are
 *    no separate integer and floating-point counters.
 * 2. The CALLER reserves 32 bytes of "shadow space" above the return address
 *    before every call, for the callee to spill those four registers into.
 *    It is unconditional. RSP must also be 16-byte aligned at the call.
 * 3. Any aggregate whose size is not exactly 1, 2, 4 or 8 bytes is passed BY
 *    REFERENCE: the caller allocates a copy and passes its address. This is why
 *    `nyn_main` below receives a *pointer* in RCX even though its parameter is
 *    written by value.
 * 4. Callee-saved registers are RBX, RBP, RDI, RSI, RSP, R12-R15 and
 *    XMM6-XMM15. RDI and RSI are callee-saved here and caller-saved on System V
 *    — the single most common way code ported between the two ABIs corrupts
 *    memory silently.
 * 5. An integer result comes back in RAX, a floating-point result in XMM0.
 */

#ifndef NYN_RUNTIME_H
#define NYN_RUNTIME_H

#include <stddef.h>
#include <stdint.h>

/* Tracing (runtime/nyn_trace.c, docs/trace.md). */
#include "nyn_trace.h"

/*
 * `str` (spec §17): an immutable UTF-8 view — a pointer and a length.
 *
 * Sixteen bytes. Under rule 3 above that means a `nyn_str` parameter is passed
 * by reference, not in two registers as it would be on System V. `length`
 * excludes any NUL terminator: §17 says string literals are NUL-terminated in
 * static storage for foreign interoperability, but that the terminator is not
 * part of the length.
 */
typedef struct {
    const uint8_t *data;
    size_t length;
} nyn_str;

/*
 * `[]str` (spec §19): a non-owning pointer and length pair over `nyn_str`.
 * Same shape, same sixteen bytes, same by-reference passing.
 */
typedef struct {
    const nyn_str *data;
    size_t length;
} nyn_str_slice;

/*
 * The program entry point (spec §88):
 *
 *     main :: fn(arguments: []str) -> i32
 *
 * lowers to exactly this symbol. Concretely, on entry:
 *
 *     RCX = a pointer to a caller-allocated `nyn_str_slice`
 *           (16 bytes: `data` at +0, `length` at +8)
 *     EAX = the exit status, on return
 *
 * RCX holds a *pointer*, not the slice itself, because a 16-byte aggregate is
 * passed by reference on this ABI (rule 3). On System V the same declaration
 * would put `data` in RDI and `length` in RSI. That difference is the ABI's,
 * not this header's, and it is spelled out here so a code generator never has
 * to rediscover it.
 *
 * The name is `nyn_main`, not `main`: C's `main` belongs to the C runtime,
 * which has already run the startup files, set up the stack and initialised
 * libc by the time Nyn code executes. The shim's `main` converts `argc`/`argv`
 * into the §19 slice representation and returns `nyn_main`'s `i32` as the
 * process exit status.
 *
 * The argument storage lives until `nyn_main` returns. A slice does not own or
 * extend the lifetime of what it points at (spec §19), so a program that
 * squirrels the pointer away past `nyn_main` is on its own.
 */
extern int32_t nyn_main(nyn_str_slice arguments);

/*
 * The interactive program entry points (spec §151.6, §88): a `program`
 * declaration's `init` and `step`, each emitted by the compiler as a C-ABI
 * wrapper that marshals to the Nyn function. The host owns the loop and calls
 * these; the program never does.
 *
 *     nyn_program_init(state_out, commands_out, arguments, argument_count)
 *         Calls `init` with the launch arguments `arguments` (an array of
 *         `argument_count` nyn_str, in order: the argv entries that are not host
 *         options or their values) and writes the first `Step`: its state to
 *         `state_out`, its command list to `commands_out`.
 *
 *     nyn_program_step(state_in, events, event_count, state_out, commands_out)
 *         Calls `step` with the state read from `state_in` and the `event_count`
 *         events at `events`, in arrival order, and writes the returned `Step`
 *         the same way.
 *
 * The byte layouts of the state, event and command values are those the
 * compiler gives the program's `S`, `E` and `C`; the caller sizes its buffers
 * from them. Neither function is called before the program's build defines it.
 */
extern void nyn_program_init(void *state_out, void *commands_out, const void *arguments,
                             size_t argument_count);
extern void nyn_program_step(const void *state_in, const void *events,
                             uint32_t event_count, void *state_out,
                             void *commands_out);

/*
 * Failure categories. Every one of these terminates the process; none of them
 * returns. Nyn has no exception unwinding (spec §58), so the runtime writes a
 * message to standard error and calls `abort()`.
 *
 * The categories are the defined traps of spec §96 plus §61's `panic`. The
 * discriminants are stable: generated code embeds them.
 */
typedef enum {
    NYN_FAILURE_PANIC = 0,
    NYN_FAILURE_BOUNDS = 1,
    NYN_FAILURE_NULL = 2,
    NYN_FAILURE_DIVIDE_BY_ZERO = 3,
    NYN_FAILURE_INVALID_SHIFT = 4,
    NYN_FAILURE_UNREACHABLE = 5
} nyn_failure_category;

/* How many categories there are — for a table-driven backend. */
#define NYN_FAILURE_CATEGORY_COUNT 6

/*
 * The one terminator. Writes
 *
 *     nyn: <category>: <detail> at <file>:<line>:<column>
 *
 * to standard error and calls `abort()`. `detail` may be an empty `nyn_str`,
 * in which case the `: <detail>` part is omitted; `file` may be empty too, in
 * which case the location reads `<unknown>`.
 *
 * Column is 1-based, matching the compiler's own diagnostics (spec §99).
 *
 * Register assignment, for a backend emitting the call: ECX = category,
 * RDX = &file, R8D = line, R9D = column, and `detail` — the fifth argument —
 * goes on the stack above the 32 bytes of shadow space, at [RSP+32], as a
 * pointer to a caller-allocated `nyn_str`.
 */
extern void nyn_fail(int32_t category, nyn_str file, uint32_t line, uint32_t column,
                     nyn_str detail);

/*
 * The six entry points a backend emits calls to. Each is `nyn_fail` with its
 * category already chosen, so a generated call site passes only a location —
 * which is fewer registers and, more importantly, means the category cannot be
 * got wrong at a call site.
 *
 * `nyn_panic` additionally carries the message §61 asks it to emit when one is
 * available; pass an empty `nyn_str` when there is none.
 */
extern void nyn_panic(nyn_str file, uint32_t line, uint32_t column, nyn_str message);
extern void nyn_fail_bounds(nyn_str file, uint32_t line, uint32_t column);
extern void nyn_fail_null(nyn_str file, uint32_t line, uint32_t column);
extern void nyn_fail_divide_by_zero(nyn_str file, uint32_t line, uint32_t column);
extern void nyn_fail_invalid_shift(nyn_str file, uint32_t line, uint32_t column);
extern void nyn_fail_unreachable(nyn_str file, uint32_t line, uint32_t column);

/*
 * Where a guard fired, as a self-contained record in read-only data.
 *
 * `nyn_trap` used to take only a check code, and the reason given here was that
 * "the source location `nyn_fail` wants is not in a register there" and that
 * widening the call "would make every guard a five-argument call with a
 * `.rdata` string per site". The first half was true and the second was a
 * conclusion about a shape nobody had tried. What every §96 trap printed for a
 * year was
 *
 *     nyn: index out of bounds at <unknown>:0:0
 *
 * on a 300 000-line program: the category, and nothing else. No file, no line,
 * no function, no index, no length.
 *
 * The record below is what makes the call *two* arguments instead of five. It
 * holds no pointer, which is the whole trick: the file name's UTF-8 follows the
 * record in the same blob and is named by a **signed offset from the record's
 * own address**, so the blob is position-independent, needs no relocation, and
 * the whole location costs one `lea` at the call site rather than a string
 * pointer, a length, a line and a column.
 *
 * Twenty bytes, four-byte aligned. `name_offset` is measured from `&site`, so
 * the bytes are at `(const uint8_t *)site + site->name_offset`. A zero
 * `name_length` means the compiler could not resolve the span to a file, and the
 * location prints as `<unknown>` — the same fallback that used to be the only
 * answer.
 *
 * `fault` is **which guard** fired, where one check code is emitted from more
 * than one guard. It exists because this file used to argue, in as many words,
 * that "restoring a detail here means telling the two guards apart, which is a
 * field on the site record and not a string" — and then not have the field.
 * Spec §14 gives signed division two faults and spec §96 gives them one trap,
 * so both guards carry `NYN_CHECK_DIVIDE_BY_ZERO` and both arrive with a
 * subject of zero; the message named the zero divisor for both, which is false
 * for `minimum / -1` and sends an author looking for a zero that is not there.
 *
 * It names the *message*, never the trap: the category, the exit path and the
 * status are the same for every value of this field, so a running program still
 * cannot tell which of the two it took, which is what §14 requires. Zero means
 * "the check's own category says it all", which is what every guard but one
 * carries.
 *
 * A site inside code the release optimiser inlined (spec §145) carries **inline
 * frames** between this header and the file name — `name_offset` is then more
 * than 20 — each naming the inlined function and the call it was inlined at;
 * `nyn_mir::StaticData::trap_site_inlined` states the layout and the shim prints
 * them after the location.
 */
typedef struct {
    uint32_t line;
    uint32_t column;
    int32_t name_offset;
    uint32_t name_length;
    uint32_t fault;
} nyn_trap_site;

/*
 * The site faults `nyn_trap_site::fault` selects between. Stable: generated
 * code embeds them, exactly as the check codes are embedded.
 */
typedef enum {
    NYN_SITE_FAULT_NONE = 0,
    NYN_SITE_FAULT_DIVISION_OVERFLOW = 1,
    /* 2 and 4 are retired (WG-2731): the names table is indexed by value. */
    NYN_SITE_FAULT_RANGE_CARDINALITY = 3,
    /* A shift guard whose count is signed: print the count signed (§14). */
    NYN_SITE_FAULT_SIGNED_SHIFT_COUNT = 5,
    /* A shift guard whose count is 128 bits: only its low word arrives. */
    NYN_SITE_FAULT_WIDE_SHIFT_COUNT = 6,
    NYN_SITE_FAULT_PARALLEL_OVERLAP = 7,
    /* `load_aligned`/`store_aligned` off a multiple of 16 (spec §129, §96). */
    NYN_SITE_FAULT_VECTOR_ALIGNMENT = 8
} nyn_site_fault;

/* How many site faults there are — for a table-driven shim. */
#define NYN_SITE_FAULT_COUNT 9

/*
 * The one entry point the *instruction selector* emits for a defined trap
 * (spec §96).
 *
 * `nyn_isel` emits `call nyn_trap` with the `nyn_mir::CheckKind` code of the
 * guard that failed, the address of that guard's `nyn_trap_site`, and then as
 * many of the guard's own operands as the check reads — which is exactly what
 * `nyn_mir::CheckKind::OPERANDS` says, and is why the argument count is not
 * fixed:
 *
 *     ECX = the CheckKind code
 *     RDX = the address of this site's `nyn_trap_site`
 *     R8  = the guard's subject, for a check that reads one
 *     R9  = the guard's bound, for a check that compares against one
 *
 * and it does not return.
 *
 * `subject` and `bound` are read **only** where the check declares them, so a
 * zero-operand trap passes two arguments and leaves R8 and R9 alone rather than
 * spending two instructions zeroing registers nothing will read. The table below
 * (`nyn_check_operands`) is this file's copy of that declaration, and the shim
 * is where the two vocabularies have to meet.
 *
 * What they *mean* is the check's own business: for `bounds` they are the index
 * and the length, for `shift-amount` the amount and the width. A category that
 * reads neither prints neither.
 *
 * The mapping from a CheckKind to a `nyn_failure_category` lives in the shim,
 * because that is where the categories are defined; the check codes themselves
 * are stable, and generated code embeds them.
 */
extern void nyn_trap(int32_t check, const nyn_trap_site *site, uint64_t subject,
                     uint64_t bound);

/*
 * Bulk memory. Nyn has no implicit allocator (spec §32/§87), and these are not
 * one: they are the two primitives a code generator needs for assigning an
 * aggregate and for zero-initialising storage (spec §31). They forward to the
 * C runtime, which is where the target's tuned implementations already are.
 */
extern void *nyn_memcpy(void *destination, const void *source, size_t count);
extern void *nyn_memset(void *destination, int32_t value, size_t count);

/*
 * The C math the `foreign pure` bindings call (WG-5827, defined in nyn_runtime.c). Each
 * forwards to the same-named export of ucrtbase.dll on Windows, the C runtime Nemora's
 * Rust-MSVC f32/f64 math calls, and not to msvcrt's. Nyn binds these names, never the
 * libm names, so a Nyn result agrees with Nemora's last bit.
 */
extern float nyn_crt_sqrtf(float a);
extern float nyn_crt_sinf(float a);
extern float nyn_crt_cosf(float a);
extern float nyn_crt_floorf(float a);
extern float nyn_crt_expf(float a);
extern float nyn_crt_exp2f(float a);
extern float nyn_crt_logf(float a);
extern float nyn_crt_acosf(float a);
extern float nyn_crt_asinf(float a);
extern float nyn_crt_tanf(float a);
extern float nyn_crt_atan2f(float y, float x);
extern float nyn_crt_powf(float base, float exponent);
extern double nyn_crt_sqrt(double a);
extern double nyn_crt_sin(double a);
extern double nyn_crt_cos(double a);
extern double nyn_crt_asin(double a);
extern double nyn_crt_exp(double a);
extern double nyn_crt_exp2(double a);
extern double nyn_crt_log(double a);
extern double nyn_crt_acos(double a);
extern double nyn_crt_atan(double a);
extern double nyn_crt_tan(double a);
extern double nyn_crt_atan2(double y, double x);
extern double nyn_crt_pow(double base, double exponent);
extern double nyn_crt_fmod(double left, double right);

/*
 * ---------------------------------------------------------------------------
 * Text (spec §17)
 * ---------------------------------------------------------------------------
 *
 * The five entry points spec §17's text operations lower to. They are here for
 * the reason `nyn_memcpy` and `nyn_memset` are here and no other: they are
 * primitives a code generator needs, and the C runtime is where the target's
 * tuned implementations already are. They are NOT an allocator and NOT an
 * effect executor — every one of them writes into storage the *caller* owns and
 * performs no I/O, opens no handle and holds no state between calls.
 *
 * `modules/nyn-lowering/src/strings.rs` emits the calls; the names are spelled
 * once there, in `strings::symbols`, and `apps/nyn/tests/string_operations.rs` (not in the repo)
 * compares the two lists.
 *
 * Every argument is a SCALAR. A `str` and a `[]u8` are two-word views
 * (spec §17, §19) and lowering decomposes each into its pointer and its length
 * before the call, so nothing here depends on how a sixteen-byte aggregate
 * crosses — which is by reference on Microsoft x64 and in two registers on
 * System V, and would otherwise be one right answer per target for a call the
 * compiler synthesises rather than the author writes.
 *
 * ---------------------------------------------------------------------------
 * The one convention every writing entry point shares
 * ---------------------------------------------------------------------------
 *
 * Each takes `(dest, capacity, at, …)` and answers the offset one past the last
 * byte written. Three cases, and none of them is a trap or a truncation:
 *
 *   at > capacity           nothing is written; the answer is `at`, unchanged.
 *   the text does not fit   nothing is written; the answer is `capacity + 1`.
 *   otherwise               the bytes are written; the answer is `at + n`.
 *
 * `capacity + 1` is strictly greater than any offset a fitting write can
 * produce, so `answer <= capacity` is an exact test for success — and because
 * an `at` above `capacity` writes nothing and returns itself, a failure is
 * ABSORBING through a chain of writes. A caller may therefore write a whole
 * line and test once at the end rather than after every call, which is what
 * makes the family usable from a language with no conditional control flow
 * (spec §110).
 *
 * A PARTIAL write is deliberately impossible. Truncating to fit would put text
 * in the buffer that no caller asked for and would report success, which is
 * this repository's own "empty is not absent" defect one category along: a
 * short answer that looks exactly like a correct one.
 */

/* Copy `length` bytes from `source`. */
extern size_t nyn_str_write(uint8_t *destination, size_t capacity, size_t at,
                            const uint8_t *source, size_t length);

/*
 * `value` in decimal, with a leading `-` when it is negative.
 *
 * Two entry points and not one, because a `uint64_t` above `INT64_MAX` widened
 * into the signed one renders as a negative number — a wrong answer in a
 * shipped artifact. `modules/nyn-lowering` picks between them from the
 * argument's own type, so `count(xs)` (a `usize`) and a frame delta (an `i32`)
 * are both spelled `str_write_int` in Nyn and both come out right.
 *
 * `INT64_MIN` is the case a hand-written fold gets wrong: negating it overflows.
 * The magnitude is taken in `uint64_t`, where `0 - (uint64_t)INT64_MIN` is
 * exactly 9223372036854775808, so the sign path costs no special case.
 */
extern size_t nyn_str_write_i64(uint8_t *destination, size_t capacity, size_t at,
                                int64_t value);
extern size_t nyn_str_write_u64(uint8_t *destination, size_t capacity, size_t at,
                                uint64_t value);

/*
 * `value` in fixed-point decimal to `digits` places.
 *
 * `digits` is clamped to 0..17: seventeen significant decimal digits is what an
 * IEEE-754 double round-trips through, and a larger request would produce
 * digits that are an artifact of the binary expansion rather than of the value.
 * A negative `digits` clamps to 0 rather than meaning "unspecified", because
 * this entry point has one behaviour and a second one selected by a sentinel is
 * two functions sharing a name.
 *
 * ---------------------------------------------------------------------------
 * The conversion is specified here, not delegated
 * ---------------------------------------------------------------------------
 *
 * This used to say that it "forwards to the platform's own formatter", on the
 * argument that "the shortest decimal that reads back as this value" is a
 * numerics problem whose only honest oracle is the platform's. That is true and
 * it is about a different question. Spec §17 does not ask for the shortest
 * round-tripping decimal — it says in as many words that this form "does not
 * guarantee round-trip recovery". It asks for the value's EXACT decimal
 * expansion rounded to a stated number of fractional places, which is an
 * exact-arithmetic question with exactly one answer, and it then names the four
 * answers a conforming implementation must give:
 *
 *     * the decimal separator is `.`;
 *     * rounding is nearest, ties to EVEN;
 *     * signed zero retains its sign;
 *     * the special values are `nan`, `inf` and `-inf` — three spellings.
 *
 * Delegating cost all four, measured on MinGW-W64 UCRT / gcc 13.2.0 rather than
 * suspected. `setlocale(LC_ALL, "de-DE")` anywhere in the process turned
 * `0.125` into `0,125`. Ties rounded half-AWAY-from-zero, so `0.5` at zero
 * places wrote `1` where §17 says `0`, `2.5` wrote `3` where §17 says `2`, and
 * `0.125` at two places wrote `0.13` where §17 says `0.12`. And the special
 * values had four spellings, not three: `nan`, `-nan(ind)` and `nan(snan)`
 * where §17 admits only `nan`.
 *
 * So this entry point computes it. A finite double is `m * 2^e` with
 * `m < 2^53`, so `|value| * 10^places` is `m * 10^places * 2^e` — an exact
 * integer when `e >= 0`, and otherwise an exact binary fraction whose discarded
 * bits ARE the remainder, which makes nearest-even three bit reads rather than
 * an approximation. `runtime/nyn_runtime.c` has the arithmetic and the width
 * argument for the intermediate.
 *
 * §92 is what makes this the contract and not an implementation detail: a
 * program's answer is a function of its source, and text whose separator moves
 * with a locale, or whose last digit moves with a C library, is not.
 *
 * **Where the answer is judged.** `apps/nyn/tests/spec02_020.rs` (removed in 4cbf1be92) compiles this
 * shim against `apps/nyn/tests/spec02_020_oracle.c` (removed in 48125d6e3), which renders the same
 * doubles from the platform's own EXACT expansion — `snprintf("%.1080f", v)`,
 * which prints a double digit for digit — rounded by string arithmetic that
 * shares nothing with the bignum below. `apps/nyn/tests/spec02_020_vectors.txt` (removed in 48125d6e3)
 * is the frozen record. The consequence for `examples/differential/52-strings` (removed, WG-2420)
 * is that its float rows now judge the digit algorithm too, because the two
 * sides no longer share one.
 *
 * **The compile-time tier does not reach this.** Spec §17 asks for "an
 * identical conversion algorithm for VM and native execution", and the way that
 * is true today is that there is one implementation and one caller: the
 * compile-time backend refuses every §17 write operation with `R4118`
 * (`modules/nyn-lowering/src/intrinsics.rs::compile_time_refusal`), naming this
 * shim as the reason. A compile-time `str_write_float` must therefore be built
 * ON this algorithm rather than beside it; `apps/nyn/tests/spec02_020.rs` (removed in 4cbf1be92) fails
 * the day the refusal stops being what happens, so nobody can add a second
 * answer quietly.
 */
extern size_t nyn_str_write_f64(uint8_t *destination, size_t capacity, size_t at,
                                double value, int32_t digits);

/*
 * Lexicographic byte order: -1, 0 or 1, and never any other value.
 *
 * Normalised, unlike C's own `memcmp` and `strcmp`, whose magnitude is
 * unspecified. A Nyn program folds this into an answer with `select`, and a
 * value that differed between platforms would make that answer differ with it
 * (spec §92).
 *
 * A prefix orders before what it is a prefix of, and two empty strings are
 * equal. Neither pointer is read when its length is zero, so a `str` over a
 * null pointer with length zero is well defined here.
 */
extern int32_t nyn_str_compare(const uint8_t *first, size_t first_length,
                               const uint8_t *second, size_t second_length);

/*
 * Spec §17's `str_from_bytes(xs) -> ?str`, as the optional's storage.
 *
 * `bytes` is checked as UTF-8 (spec §17). When it is valid, the discriminant
 * at `tag` is written `1` (`OptionalRepr::PRESENT`) and the two words at `view`
 * are the data pointer and the length, in `StaticData`'s order. When it is not,
 * nothing is written, so storage the caller zeroed stays the absent optional
 * (`OptionalRepr::ABSENT` is zero). The check is total: no input traps.
 */
extern void nyn_str_from_bytes(const uint8_t *bytes, size_t length,
                               uint8_t *tag, size_t *view);

/*
 * Spec §13's `f16`, widened and narrowed (spec §15, §37).
 *
 * x86-64 without AVX512-FP16 has no half-precision register and no
 * half-precision arithmetic: F16C's `vcvtph2ps`/`vcvtps2ph` convert rather than
 * compute, and they are VEX-encoded only — GNU `as` answers "no such
 * instruction" to a legacy-SSE `cvtph2ps`. So an `f16` value travels as sixteen
 * bits in an *integer* register, which is also what gcc's own `_Float16` does
 * on this ABI (`_Float16 second(_Float16 a, _Float16 b)` compiles to
 * `mov eax, edx`, measured), and every operation on one is: widen, compute at
 * binary64, round back. Generated code calls these two at each boundary.
 *
 * Under rule 1 above, `nyn_f16_to_f64` takes its argument in `CX` and returns
 * in `XMM0`; `nyn_f64_to_f16` takes `XMM0` and returns in `AX`.
 *
 * The widening is exact — every binary16 value is a binary64 value — and the
 * narrowing rounds to nearest with ties to even, which is what spec §37's `as`
 * performs. One rounding per operation and no more: binary16 carries eleven
 * significand bits, `2p + 2` is 24, and binary64 has 53, so computing in
 * binary64 and rounding once gives the same answer as rounding the exact
 * result.
 *
 * **These are not a second binary16.** They are a transliteration of
 * `crates/nyn-bytecode/src/floats.rs`, which is the compiler's own — the one a
 * `#run` folds with — and `apps/nyn/tests/spec02_019.rs` (removed in 4cbf1be92) judges them against it
 * over all 65 536 patterns in both directions. Spec §15 asks for "an identical
 * conversion algorithm for VM and native execution", and this is how that is
 * true rather than hoped for.
 */
extern double nyn_f16_to_f64(uint16_t pattern);
extern uint16_t nyn_f64_to_f16(double value);

/* Spec §14's division and remainder at 128 bits (NYN-02-018).
 *
 * x86-64 has no 128-by-128 divide instruction. `div` and `idiv` take a 128-bit
 * dividend in `RDX:RAX` and a **64-bit** divisor, and trap when the quotient
 * does not fit in 64 bits — which is the common case here — so there is no
 * instruction sequence to inline and this is not a shortcut around one.
 * `modules/nyn-lowering/src/wide_division.rs` lowers both operators to these
 * two entry points, exactly as `halves.rs` lowers every `f16` operation to
 * `nyn_f16_to_f64`/`nyn_f64_to_f16`, and for the same reason: the bytes exist
 * once per program instead of at every operator.
 *
 * **Everything travels by address, and that is what makes them callable at
 * all.** A 128-bit value crossing a call boundary is the other half of
 * NYN-02-018 and is still `R4206`; four pointers are four ordinary 64-bit
 * integers, which is Win64's four register slots exactly, so these need none of
 * the ABI work they are waiting on. Each pointer names two little-endian
 * 64-bit words, low word first — the order
 * `crates/nyn-mir/src/symbols.rs` already records for a 128-bit static.
 *
 * **They are written from 64-bit words on purpose, and never `__int128`.**
 * `examples/differential/84-wide-integer` (removed, WG-2420) judges this compiler against gcc's
 * `__int128`, and gcc's `__int128` division *is* libgcc's `__udivti3`. A shim
 * that called the same routine would make the oracle compare libgcc with
 * itself — agreement guaranteed, and evidence of nothing. Written this way
 * there are three independent implementations: the VM folds with Rust's
 * `i128`, the running program uses the binary long division below, and the
 * oracle uses libgcc, so two of the three agreeing is a fact.
 *
 * The divisor is never zero and the signed pair is never `i128::MIN / -1`:
 * spec §96's guards are emitted **before** the call and trap there, which is
 * why these have no failure mode and return no status. A caller that skipped
 * the guard would get the loop's answer for a zero divisor, so the guard is
 * part of the contract rather than a belt over it.
 */
extern void nyn_udivmod128(const uint64_t *dividend, const uint64_t *divisor,
                           uint64_t *quotient, uint64_t *remainder);
extern void nyn_divmod128(const uint64_t *dividend, const uint64_t *divisor,
                          uint64_t *quotient, uint64_t *remainder);

/* Spec §37's conversions between a 128-bit integer and a float (NYN-02-018).
 *
 * `cvtsi2sd` and `cvtsi2ss` take **64** bits, and x86-64 has no instruction
 * that reads a 128-bit integer into a floating-point register or writes one
 * back, so these are the same kind of routine the division above is and are
 * permitted by the same clause of NYN-02-018's Assignment: *"using word pairs
 * or versioned runtime helpers"*. `modules/nyn-lowering/src/wide_float.rs`
 * lowers every §37 conversion with a 128-bit end to one of them.
 *
 * The 128-bit side always travels as a pointer to two little-endian 64-bit
 * words, low word first — the order `crates/nyn-mir/src/symbols.rs` records for
 * a 128-bit static and the order the division entry points above use. The float
 * side travels as itself, which under rule 1 above means `XMM0`.
 *
 * **Each answer is rounded once.** An integer-to-float conversion reduces the
 * magnitude to a 64-bit significand with everything below it folded into bit
 * zero, then converts that significand and scales by an exact power of two, so
 * a 128-bit value reaches binary32 without passing through binary64 — a route
 * that would round twice and can differ in the last bit.
 *
 * **A float-to-integer conversion truncates toward zero and saturates**, which
 * is spec §37's rule and **not** what C's own conversion does: `(__int128) d`
 * for a `d` past the destination's range is undefined behaviour in C, so gcc is
 * deliberately not the judge of those cases. `crates/nyn-bytecode`'s compile-
 * time fold is, and it already implements §37: a NaN produces zero, a value at
 * or beyond the maximum produces the maximum, and one at or beyond the minimum
 * produces the minimum. The two are compared over a corpus by
 * `apps/nyn/tests/spec02_018.rs` (removed in 4cbf1be92).
 *
 * There is no entry point from binary32 to a 128-bit integer, and that is not a
 * gap: every binary32 value is exactly a binary64 value, so the compiler widens
 * first and the whole conversion is still one truncation.
 */
extern double nyn_i128_to_f64(const uint64_t *value);
extern double nyn_u128_to_f64(const uint64_t *value);
extern float nyn_i128_to_f32(const uint64_t *value);
extern float nyn_u128_to_f32(const uint64_t *value);
extern void nyn_f64_to_i128(double value, uint64_t *out);
extern void nyn_f64_to_u128(double value, uint64_t *out);

/*
 * Buffer storage (spec §4.5, §5.2): the per-step arena and the state heap.
 *
 * A `Buffer(T)` is allocated by an explicit producing expression and released
 * at its last use (§4.5). Its storage comes from one of two regions the host
 * supplies once, with `nyn_buffer_arenas_init`:
 *
 *   NYN_ARENA_STEP   bump allocation. Storage is reclaimed all at once by
 *                    `nyn_arena_reset_step`, which the host calls between steps
 *                    (§5.2, step 4). A release here is counted and reduces the
 *                    live byte count, but reclaims no memory.
 *   NYN_ARENA_STATE  the state heap. A block of up to 64 KiB is rounded to one of
 *                    44 small classes (16, 32, 48, 64, then four per power of two:
 *                    80, 96, 112, 128, 160, ... 65536) and reuses a freed block of its
 *                    class. A larger block is a run of whole 64 KiB pages, its size rounded up to a half of
 *                    the request's power of two (1.5x steps, so `append` grows it
 *                    geometrically), placed
 *                    first-fit from a free-run list that splits a larger run and merges
 *                    neighbours on release, and carved from the frontier when no run
 *                    fits. A freed run at the top of the heap returns to the frontier.
 *
 * The step arena rounds a request up to a power-of-two class of at least 16 bytes.
 * The caller must release with the same `bytes` it allocated with, because the block
 * size is derived from that number and nothing else. A zero-byte request owns no block
 * and answers NULL: the release of a zero-length buffer is skipped (docs/ownership.md).
 *
 * `nyn_buffer_live_bytes` counts block bytes: the step arena's power-of-two class, or
 * the state heap's block (small class or large size class). Requested bytes are not
 * counted. So `live + free = frontier` holds for the state heap, and a large buffer
 * raises live by its large size class (at most 1.5 times its bytes, a 64 KiB multiple).
 *
 * Exhaustion is the defined trap of §96, never undefined behaviour: the
 * runtime reports it through `nyn_panic` (which terminates the process) when a
 * request cannot be placed in its arena. None of these entry points returns
 * NULL.
 */
typedef enum {
    NYN_ARENA_STEP = 0,
    NYN_ARENA_STATE = 1
} nyn_arena_kind;

/* How many arena kinds there are — for a table-driven backend. */
#define NYN_ARENA_KIND_COUNT 2

/*
 * Hand the runtime its backing storage. `step_base` and `state_base` may be
 * NULL with a zero capacity, in which case any allocation from that region is
 * an exhaustion trap. Resets the free lists, the live counts and every counter.
 */
extern void nyn_buffer_arenas_init(uint8_t *step_base, size_t step_capacity,
                                   uint8_t *state_base, size_t state_capacity);

/*
 * As `nyn_buffer_arenas_init`, but the state heap is a growable reservation the
 * runtime makes: `state_reserve` bytes of address space (VirtualAlloc MEM_RESERVE
 * on Windows, mmap PROT_NONE elsewhere), committed in 64 KiB steps as the bump
 * frontier advances. The reservation is the cap. A request that does not fit in
 * it traps, and so does a commit the OS refuses; both messages name the request's
 * size. A reservation the OS refuses traps at once. Any earlier reservation is
 * released. The host sizes it with `--heap-cap MIB` (executors/README.md).
 */
extern void nyn_buffer_arenas_init_reserved(uint8_t *step_base, size_t step_capacity,
                                            size_t state_reserve);

/*
 * Allocate `bytes` bytes aligned to `align` (a power of two) from `arena_kind`.
 * Traps on exhaustion and on an invalid alignment or kind.
 */
extern void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind);

/*
 * Release a block previously returned by `nyn_buffer_alloc` with the same
 * `bytes` and `arena_kind`. Traps if `ptr` does not lie in that region or if
 * the release would make the live byte count negative. A NULL `ptr` is a no-op:
 * it is the storage of a buffer whose ownership moved to `append`.
 */
extern void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind);

/*
 * Grow the block at `ptr`, which holds `old_bytes`, so that it holds `new_bytes`
 * (`new_bytes >= old_bytes`), and return its address. A block's size is a function
 * of its byte count (see the arena notes above), so when both counts give one size
 * the block already has room: that case returns `ptr` unchanged and allocates
 * nothing. A large state block whose following bytes are free grows in place. Any
 * other growth allocates a block of the new size, copies the old bytes across, and
 * releases the old block. A NULL `ptr` (an empty buffer whose storage was consumed)
 * allocates fresh.
 */
/* Whether compiled code may answer an in-class grow itself (the LLVM back end's inline fast path of `append`, WG-6054);
 * set by the arenas' initialisation, 0 under NYN_HEAP_CHECK. See `nyn_runtime.c`. */
extern int nyn_buffer_grow_fast_ok;
extern void *nyn_buffer_grow(void *ptr, size_t old_bytes, size_t new_bytes, size_t align,
                             nyn_arena_kind arena_kind);

/*
 * A new block holding `first_bytes` bytes of `first` followed by `second_bytes`
 * bytes of `second`. Neither source is released: `concat` copies and leaves its
 * operands to their own owners.
 */
extern void *nyn_buffer_concat(const void *first, size_t first_bytes, const void *second,
                               size_t second_bytes, size_t align, nyn_arena_kind arena_kind);

/* Reclaim every step-arena allocation at once. The state heap is not affected. */
extern void nyn_arena_reset_step(void);

/*
 * The pool a pool-less parallel operation runs on (spec §130, WG-2415).
 *
 * `parallel_map(xs, f)` and `parallel_map_with(xs, context, f)` take no pool
 * argument, so the lanes run on the pool this function names. It answers a
 * `nyn_work_handle *` the host opened, or NULL when the host set none, in which
 * case every lane runs on the calling thread. The shim's weak default answers
 * NULL. A host supplies a strong definition to choose its pool: the Work
 * Executor's host object (executors/work/nyn_work_host.c) answers the pool
 * `--workers N` opened, and a program's own C probe may define another.
 * Results never depend on the answer, because the steps are pure (spec §130).
 */
extern void *nyn_work_pool_current(void);

/*
 * The host's `--workers N` pool (nyn_runtime.c, `nyn_host_open_workers`).
 * `nyn_host_work_open(N)` answers an opened pool of N workers, or NULL;
 * `nyn_host_work_close(pool)` closes it. The Work Executor's host object
 * (executors/work/nyn_work_host.c) defines both. Without it the shim's weak
 * defaults refuse `--workers N` for N > 0 and link unchanged.
 */
extern void *nyn_host_work_open(uint32_t workers);
extern void nyn_host_work_close(void *pool);

/*
 * The participant count the host chose without `--workers` (`--threads N`, else NYN_THREADS,
 * else 0 for every logical processor); the Work Executor's host object opens a pool of that
 * size lazily (docs/parallel.md section 4.1). `nyn_host_work_close(NULL)` closes that pool.
 */
extern void nyn_host_work_threads(uint32_t threads);

/*
 * Whether more than one thread may use the buffer storage (docs/parallel.md section 5). The
 * Work Executor's host object sets it before it starts a worker and clears it after the last
 * one has joined; while set, alloc, release, grow and concat run inside one lock.
 */
extern void nyn_buffer_set_shared(int shared);

/*
 * The first-trap election (docs/parallel.md section 4.3): `nyn_trap` and `nyn_fail` call it
 * before they print. A weak no-op here; the Work Executor defines it strongly.
 */
extern void nyn_work_trap_elect(void);

/* Counters for the §132 telemetry. The counts are cumulative since the last init. */
extern uint64_t nyn_buffer_allocations(nyn_arena_kind arena_kind);
extern uint64_t nyn_buffer_releases(nyn_arena_kind arena_kind);
/* Block bytes allocated and not yet released (see the arena notes above). */
extern size_t nyn_buffer_live_bytes(nyn_arena_kind arena_kind);
/* The largest value `nyn_buffer_live_bytes` has reached. */
extern size_t nyn_buffer_high_water(nyn_arena_kind arena_kind);
/* Bytes carved from the arena's base so far: the top of the used range. */
extern size_t nyn_buffer_frontier(nyn_arena_kind arena_kind);

/*
 * Program host loop (spec §151.6, `docs/pure-nyn.md` §5.2).
 *
 * A program that exports the step ABI is run by the C `main` in nyn_runtime.c:
 * `nyn_program_init` once, then repeatedly gather events, `nyn_program_step`,
 * dispatch the returned command list, and reset the step arena, until a command
 * list holds `exit(code)`. A program with a plain `main` (`nyn_main`) keeps the
 * entry it always had: the host loop runs only when `nyn_program_init` is linked
 * from a program rather than from the weak default in nyn_runtime.c.
 *
 * The three program entry points are emitted by the compiler (§116). Their
 * weak defaults live in nyn_runtime.c, so a program with only `nyn_main` links.
 * `nyn_program_dispatch` and `nyn_program_take_results` are the executor's entries
 * (executors/effect/nyn_effects.c); their weak defaults are no-ops, so the runtime
 * links without the executor.
 *
 * Records and batches. A command or an event is one 24-byte record, identical in
 * layout to `nyn_program_envelope` in executors/effect/nyn_effects.h. A batch is
 * the list of records a step reads or writes, followed by the byte region the
 * records' payload ranges index:
 *
 *     offset  0  uint32_t           count        records in use
 *     offset  4  uint32_t           reserved     commands of the list the wire could not encode or fit
 *                                                 (libraries/program/src/wire.nyn); zero when none. A
 *                                                 non-zero count refuses the whole list, and nothing runs.
 *     offset  8  uint64_t           byte_count   bytes in use in `bytes`
 *     offset 16  nyn_program_record records[NYN_PROGRAM_MAX_RECORDS]
 *     then       uint8_t            bytes[NYN_PROGRAM_BYTE_CAPACITY]
 *
 * `events` in `nyn_program_step` points at such a batch, and `event_count` is its
 * `count`. `commands_out` in `nyn_program_init` and `nyn_program_step` points at
 * one too, and the program writes its `count`, records and bytes into it.
 *
 * The family numbers are the one table stated in
 * `crates/nyn-effects/src/program.rs` (`FAMILY_CODES`) and mirrored in
 * `executors/effect/nyn_effects.h`; the test in program.rs reads both headers and
 * fails when they disagree. Time (1) is the host's tick event and Stop (9) is the
 * exit command it reads itself; the rest are the executor's. The kind numbers
 * below are the host's reading of those two families.
 */

#define NYN_PROGRAM_MAX_RECORDS 256u
#define NYN_PROGRAM_BYTE_CAPACITY 65536u
#define NYN_PROGRAM_STATE_CAPACITY 65536u

/* The family table (see above). Identical in executors/effect/nyn_effects.h. */
#define NYN_PROGRAM_FAMILY_RESERVED 0u
#define NYN_PROGRAM_FAMILY_TIME 1u
#define NYN_PROGRAM_FAMILY_INPUT 2u
#define NYN_PROGRAM_FAMILY_WINDOW 3u
#define NYN_PROGRAM_FAMILY_FILE 4u
#define NYN_PROGRAM_FAMILY_RENDER 5u
#define NYN_PROGRAM_FAMILY_WRITE 6u
#define NYN_PROGRAM_FAMILY_NETWORK 7u
#define NYN_PROGRAM_FAMILY_AUDIO 8u
#define NYN_PROGRAM_FAMILY_STOP 9u
/* Host-owned storage: payload u64 address, u64 length. Released by nyn_program_release_owned (WG-2681). */
#define NYN_PROGRAM_FAMILY_OWNED 10u
/* The device family: replays a recorded device command stream on Vulkan (executors/effect/nyn_effect_device_stream.h). */
#define NYN_PROGRAM_FAMILY_DEVICE 11u
/* The inspect family: `nyn inspect` requests and the program's answers (runtime/nyn_inspect_live.c, docs/inspect.md). */
#define NYN_PROGRAM_FAMILY_INSPECT 12u
#define NYN_PROGRAM_FAMILY_TEST_LINKED 0xF0000001u
#define NYN_PROGRAM_FAMILY_TEST_UNLINKED 0xF0000002u

/* Kinds the host itself produces or reads: tick(delta, logical_tick) and exit(code). */
#define NYN_PROGRAM_KIND_TICK 0u
#define NYN_PROGRAM_KIND_EXIT 0u

typedef struct {
    uint32_t family;         /* the command or event family */
    uint32_t kind;           /* the member of that family */
    uint64_t identity;       /* the producer's request identity; zero is "none" */
    uint32_t payload_offset; /* start of the bytes in the batch's byte region */
    uint32_t payload_length; /* number of those bytes */
} nyn_program_record;

_Static_assert(sizeof(nyn_program_record) == 24, "a program record is 24 bytes");

typedef struct {
    uint32_t count;
    uint32_t reserved;
    uint64_t byte_count;
    nyn_program_record records[NYN_PROGRAM_MAX_RECORDS];
    uint8_t bytes[NYN_PROGRAM_BYTE_CAPACITY];
} nyn_program_batch;

/* The program's entry points. Weak defaults are defined in nyn_runtime.c. */
extern void nyn_program_init(void *state_out, void *commands_out, const void *arguments,
                             size_t argument_count);
extern void nyn_program_step(const void *state_in, const void *events, uint32_t event_count,
                             void *state_out, void *commands_out);

/*
 * The size in bytes of the program's encoded `State`, which a snapshot writes and a
 * restore reads (`--snapshot-at`, `--restore`). Its weak default in nyn_runtime.c
 * is NYN_PROGRAM_STATE_CAPACITY; a program whose state is smaller defines it.
 */
extern size_t nyn_program_state_size(void);

/*
 * Perform a step's command list in list order. Defined by the effect executor
 * (executors/effect/nyn_effects.c), which performs every command except stop and
 * keeps the replies. Without the executor linked, the weak default does nothing.
 * The host calls it after `nyn_program_init` and after each `nyn_program_step`.
 *
 * Results. The replies are not returned here: the executor holds them, and
 * `nyn_program_take_results` appends them to a step's event batch. The host calls
 * it immediately before each `nyn_program_step`, after the step's own events are
 * gathered, and its results follow that step's own events in the order the commands
 * were performed. Both entries have weak defaults in nyn_runtime.c that do nothing;
 * the executor's strong definitions replace them when it is linked.
 */
#ifdef NYN_DEV_TRACE
/* The development build passes the caller's effect capture (executors/effect/nyn_effect_trace.h); NULL records nothing. */
struct nyn_effect_trace;
extern void nyn_program_dispatch(const nyn_program_batch *commands, struct nyn_effect_trace *trace);
#else
extern void nyn_program_dispatch(const nyn_program_batch *commands);
#endif
extern void nyn_program_take_results(nyn_program_batch *events);

/*
 * Release every NYN_PROGRAM_FAMILY_OWNED record of `batch`: each names a state-heap block that the
 * program and the host handed across, and is released exactly once. The host calls it after a command
 * list is performed (or refused) and after a step has consumed its event batch (WG-2681).
 */
extern void nyn_program_release_owned(const nyn_program_batch *batch);

/*
 * Service the executor's external sources once per host step. The host calls it
 * immediately before `nyn_program_take_results`, so whatever it queues (the
 * window executor's events, which its window thread queued since the last step, are
 * the ones today) is delivered to that step.
 * Its weak default does nothing, so the runtime links without the executor.
 */
extern void nyn_program_poll(void);

/*
 * Load what the executors need before the first step: the device loader for the render family. The host
 * calls it once, before `nyn_program_init`, in a program run and in a batch entry (nyn_exit_entry.c). The
 * executor resolves `vulkan-1.dll` without loading it, and a Nyn program has no call that loads a module,
 * so the loader is loaded here. Its weak default does nothing.
 */
extern void nyn_program_preload(void);

#endif /* NYN_RUNTIME_H */
