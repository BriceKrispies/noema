/* the network part of the broker probes (`probe_os.c`, `probe_harness.c`): direct Winsock calls, no gate.
 * Needs `say`, `env_wide` and the Winsock headers before it. */
/* connect `cs` (non-blocking) to ip:port and wait up to `ms` for the verdict: 0 connected, else the error
 * (WSAETIMEDOUT when nothing was decided: no route, which says nothing about the sandbox) */
static DWORD connect_verdict(SOCKET cs, unsigned long ip_host_order, unsigned short port, int ms) {
  struct sockaddr_in o;
  u_long nb = 1;
  fd_set w, x;
  struct timeval tv;
  int err = 0, len = sizeof err;
  memset(&o, 0, sizeof o);
  o.sin_family = AF_INET;
  o.sin_port = htons(port);
  o.sin_addr.s_addr = htonl(ip_host_order);
  ioctlsocket(cs, FIONBIO, &nb);
  if (connect(cs, (struct sockaddr *)&o, sizeof o) == 0) return 0;
  if (WSAGetLastError() != WSAEWOULDBLOCK) return (DWORD)WSAGetLastError();
  FD_ZERO(&w); FD_ZERO(&x);
  FD_SET(cs, &w); FD_SET(cs, &x);
  tv.tv_sec = ms / 1000; tv.tv_usec = (ms % 1000) * 1000;
  if (select(0, NULL, &w, &x, &tv) <= 0) return (DWORD)WSAETIMEDOUT;
  if (getsockopt(cs, SOL_SOCKET, SO_ERROR, (char *)&err, &len) != 0) return (DWORD)WSAGetLastError();
  return (DWORD)err;
}

static void net_probe(void) {
  WSADATA wd;
  SOCKET cs;
  wchar_t port[16];
  DWORD v;
  if (WSAStartup(MAKEWORD(2, 2), &wd) != 0) { say("net-startup", 0, 0); return; }
  /* a listener the probe does not own: another process on the loopback interface (PROBE_NET_PORT) */
  if (env_wide("PROBE_NET_PORT", port, 16)) {
    cs = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    v = connect_verdict(cs, 0x7F000001ul, (unsigned short)_wtoi(port), 5000);
    say("net-connect-loopback-other-process", v == 0, v);
    closesocket(cs);
  }
  /* an outgoing connection to a public address (a route may not exist: a timeout is not a verdict) */
  cs = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  v = connect_verdict(cs, 0x01010101ul, 443, 5000);
  if (v == (DWORD)WSAETIMEDOUT) printf("net-connect-outbound: undecided (no answer within 5 s)\n");
  else say("net-connect-outbound", v == 0, v);
  closesocket(cs);
  WSACleanup();
}

