/* The executor's marker, as in codegen/runtime/noema_rt.c (WG-6428): code that may call the OS lives in the
 * section ".nxexec".  The fixtures of the byte check (scripts/pecheck-fixtures.sh) use it the same way. */
#ifndef NX_EXEC
#define NX_EXEC __attribute__((section(".nxexec"), noinline))
#endif
