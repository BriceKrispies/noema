/* The program part of the broker fixture (WG-6429): what a generated program does that touches no OS
 * function: registers its manifest (any file read) and ends its prologue.  Built, with the runtime, the
 * executor and the broker before it, by `scripts/broker-probe.sh` and checked by `noema-pecheck`. */
uint8_t *main_entry(void) {
  for (unsigned k = 24; k <= 28; k++) nrt_auth_cap(k | 0x100u, 0);
  nrt_auth_done();
  return nrt_mk_int(0);
}
