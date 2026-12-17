/* Lake links this wrapper into its executables, including tools which don't
   import the Lean telemetry module. Keep the original Lean startup sequence,
   task manager and error handler. Only the main callback is decorated. */
#include <lean/lean.h>
#include <stdlib.h>

typedef lean_object *(*entry_fn)(int, char **);
extern lean_object *__real_lean_run_main(entry_fn, int, char **);
extern void __real_lean_io_mark_end_initialization(void);
extern lean_object *initialize_noema_NoemaShell_AutoTelemetry(uint8_t);
extern lean_object *noema_record_main(lean_object *);
static entry_fn entry;
static char *executable;
static int initialized;

void __wrap_lean_io_mark_end_initialization(void) {
    lean_object *r = initialize_noema_NoemaShell_AutoTelemetry(1);
    initialized = lean_io_result_is_ok(r);
    lean_dec(r);
    __real_lean_io_mark_end_initialization();
}

static lean_object *recorded(int argc, char **argv) {
    executable = argv[0];
    lean_object *args = lean_box(0);
    for (int i = argc - 1; i > 0; --i) {
        lean_object *node = lean_alloc_ctor(1, 2, 0);
        lean_ctor_set(node, 0, lean_mk_string(argv[i]));
        lean_ctor_set(node, 1, args);
        args = node;
    }
    return noema_record_main(args);
}

lean_object *__wrap_lean_run_main(entry_fn fn, int argc, char **argv) {
    entry = fn;
    return __real_lean_run_main(initialized ? recorded : fn, argc, argv);
}

/* invoke borrows the list through the entire call. Generated run_main copies
   every string, including for a main which ignores command-line arguments. */
lean_object *noema_invoke_main(b_lean_obj_arg args) {
    int n = 1;
    for (lean_object *p = args; lean_obj_tag(p); p = lean_ctor_get(p, 1)) ++n;
    char **argv = malloc((size_t)(n + 1) * sizeof(char *));
    if (!argv) lean_internal_panic_out_of_memory();
    argv[0] = executable;
    int i = 1;
    for (lean_object *p = args; lean_obj_tag(p); p = lean_ctor_get(p, 1))
        argv[i++] = (char *)lean_string_cstr(lean_ctor_get(p, 0));
    argv[n] = NULL;
    lean_object *r = entry(n, argv);
    free(argv);
    return r;
}
