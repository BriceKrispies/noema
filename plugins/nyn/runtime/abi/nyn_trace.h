/*
 * Tracing for every Nyn program: the C side's entry points (runtime/nyn_trace.c, docs/trace.md).
 *
 * The runtime defines these. An executor includes this header with NYN_TRACE_WEAK defined, so its
 * references are weak and a test driver that links the executor without the runtime still links;
 * it then calls nyn_trace_on(), which is 0 when the runtime is absent or the run is not traced.
 * Every other entry point does nothing when the run is not traced, so a caller tests
 * nyn_trace_on() once and skips the rest of its tracing work.
 */
#ifndef NYN_TRACE_H
#define NYN_TRACE_H

#include <stddef.h>
#include <stdint.h>

/* What a span is: the summary groups by kind, and the timeline uses it as the event category. */
#define NYN_TRACE_KIND_OTHER 0u
#define NYN_TRACE_KIND_FUNCTION 1u /* a Nyn function: name is its index in the function table */
#define NYN_TRACE_KIND_TASK 2u     /* one chunk of a parallel operation on one thread: arg = lo << 32 | lanes */
#define NYN_TRACE_KIND_PARALLEL 3u /* a parallel operation on its dispatching thread: arg = lanes */
#define NYN_TRACE_KIND_EFFECT 4u   /* one performed command, named family.kind */
#define NYN_TRACE_KIND_WAIT 5u     /* a thread waiting: for a fence, for the other lanes of a dispatch */
#define NYN_TRACE_KIND_GPU 6u      /* GPU work, on a GPU track, read back from timestamps */
#define NYN_TRACE_KIND_STEP 7u     /* a program's step or init, called by the host */
#define NYN_TRACE_KIND_IO 8u       /* a file read or write, or a readback */
#define NYN_TRACE_KINDS 9u

#ifdef NYN_TRACE_WEAK
#define NYN_TRACE_LINK __attribute__((weak))
#else
#define NYN_TRACE_LINK
#endif

NYN_TRACE_LINK extern int nyn_trace_enabled(void);
NYN_TRACE_LINK extern uint32_t nyn_trace_intern(uint32_t kind, const char *text, size_t length);
NYN_TRACE_LINK extern uint32_t nyn_trace_name(uint32_t kind, const char *text);
NYN_TRACE_LINK extern uint32_t nyn_trace_track(const char *name);
NYN_TRACE_LINK extern void nyn_trace_thread_name(const char *name);
NYN_TRACE_LINK extern void nyn_trace_begin(uint32_t kind, uint32_t name, uint64_t arg);
NYN_TRACE_LINK extern void nyn_trace_end(void);
NYN_TRACE_LINK extern void nyn_trace_span(uint32_t kind, uint32_t name, uint64_t start, uint64_t end, uint64_t arg,
                                          uint32_t track, uint32_t depth);
NYN_TRACE_LINK extern uint64_t nyn_trace_ticks(void);
NYN_TRACE_LINK extern uint64_t nyn_trace_ticks_from_qpc(uint64_t qpc);
NYN_TRACE_LINK extern uint64_t nyn_trace_ticks_from_ns(uint64_t ns);

/*
 * The profiling store (runtime/nyn_store.c, docs/trace.md section 8). A timing output (NYN_DV_PASS_TIMING,
 * NYN_DV_FRAME_TIMING, NYN_HOST_TIMING) whose value is `1`, `on`, `store` or `db` writes into the store; any other value
 * is a file path, written as before. nyn_store_open opens the store once (and starts the writer if no trace did); it
 * answers whether rows reach it. nyn_store_record queues one row for the writer thread (a lock, a copy: never SQLite on
 * the caller's thread).
 */
#define NYN_STORE_GPU_PASS 1u /* values: frame window record opcode ns; text: pass pipeline */
#define NYN_STORE_FRAME 2u    /* values: idx t0 t1 t2 t3 t4 a b c; text: kind */
#define NYN_STORE_HOST 3u     /* values: step family kind step_ns ns */

NYN_TRACE_LINK extern int nyn_store_open(void);
NYN_TRACE_LINK extern void nyn_store_record(uint32_t table, const uint64_t *values, uint32_t count, const char *text0,
                                            const char *text1);
NYN_TRACE_LINK extern void nyn_store_present_mode(const char *mode);

/* Whether an output variable's value names the store rather than a file or directory. */
static inline int nyn_profile_names_store(const char *value)
{
    static const char *const words[] = {"1", "on", "store", "db"};
    unsigned at;
    if (value == 0) {
        return 0;
    }
    for (at = 0; at < 4u; ++at) {
        const char *a = value;
        const char *b = words[at];
        while (*a != 0 && *b != 0 && (*a | 0x20) == *b) {
            ++a;
            ++b;
        }
        if (*a == 0 && *b == 0) {
            return 1;
        }
    }
    return 0;
}

#ifdef NYN_TRACE_WEAK
/* Whether the store can be opened: the runtime is linked and the store opened. */
static inline int nyn_store_on(void)
{
    return nyn_store_open != NULL && nyn_store_open();
}

/* Whether this run is traced: the runtime is linked and armed tracing. */
static inline int nyn_trace_on(void)
{
    return nyn_trace_enabled != NULL && nyn_trace_enabled();
}
#endif

/* The runtime's own lifecycle and the hooks generated code reaches (not for executors). */
#ifndef NYN_TRACE_WEAK
extern volatile uint8_t nyn_trace_armed;
extern void nyn_trace_start(int *argc, char **argv);
extern void nyn_trace_finish(void);
extern void nyn_trace_fn_enter(uint32_t index, const void *site);
extern void nyn_trace_fn_leave(uint32_t index);
#endif

#endif /* NYN_TRACE_H */
