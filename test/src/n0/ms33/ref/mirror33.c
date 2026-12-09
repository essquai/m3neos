/* mirror33.c - the run-time tests of src/Hello.m3 (T1..T13), transliterated to C over the
   twin procedures of ref33.c, and run NATIVELY on any host.  It does not test m3x86; it tests
   the tests: that the values they expect (old value returned, "expected" refreshed by a
   failed swap, wrap-around, neighbours untouched ...) are what the operations really give.
   "make mirror" builds and runs it and diffs the output with expected.txt. */
#include <stdio.h>
#include <limits.h>
#include "ref33.c"

#define SEQ __ATOMIC_SEQ_CST
#define RLX __ATOMIC_RELAXED
#define ST(x, v)  __atomic_store_n (&(x), (v), SEQ)
#define LD(x)     __atomic_load_n (&(x), SEQ)
#define FETCHINC(x, n) __atomic_fetch_add (&(x), (n), SEQ)
#define FIRST_ INT_MIN
#define LAST_  INT_MAX

static void ck (int *f, int n, int ok) { if (!ok && *f == 0) *f = n; }
static void set (int v) { ST (A, v); }
static int  get (void) { return LD (A); }

static void do_st (int k) { switch (k) { case 0: Hello__StRlx (); break; case 1: Hello__StRel (); break; default: Hello__StSeq (); } }
static void do_ld (int k) { switch (k) { case 0: Hello__LdRlx (); break; case 1: Hello__LdAcq (); break; default: Hello__LdSeq (); } }
static void do_sw (int k) { switch (k) { case 0: Hello__SwRlx (); break; case 1: Hello__SwRel (); break; case 2: Hello__SwAcq (); break; case 3: Hello__SwAcR (); break; default: Hello__SwSeq (); } }
static void do_cs (int k) { switch (k) { case 0: Hello__CsSeqSeq (); break; case 1: Hello__CsAcRAcq (); break; case 2: Hello__CsAcqRlx (); break; case 3: Hello__CsRelRlx (); break; default: Hello__CsRlxRlx (); } }
static void do_fi (int k) { switch (k) { case 0: Hello__FiRlx (); break; case 1: Hello__FiAcR (); break; default: Hello__FiSeq (); } }
static void do_fd (int k) { switch (k) { case 0: Hello__FdRlx (); break; case 1: Hello__FdAcR (); break; default: Hello__FdSeq (); } }
static void do_fo (int k) { switch (k) { case 0: Hello__FoRlx (); break; case 1: Hello__FoAcR (); break; default: Hello__FoSeq (); } }
static void do_fa (int k) { switch (k) { case 0: Hello__FaRlx (); break; case 1: Hello__FaAcR (); break; default: Hello__FaSeq (); } }
static void do_fx (int k) { switch (k) { case 0: Hello__FxRlx (); break; case 1: Hello__FxAcR (); break; default: Hello__FxSeq (); } }

static int T1 (void) {
  int f = 0;
  for (int s = 0; s <= 2; s++) {
    B = 100 + s; do_st (s);
    for (int l = 0; l <= 2; l++) { C = 0; do_ld (l); ck (&f, 1 + 3 * s + l, C == 100 + s); }
  }
  return f;
}
static int T2 (void) {
  int f = 0, v[5] = { 0, 1, -1, LAST_, FIRST_ };
  for (int i = 0; i <= 4; i++) {
    B = v[i]; Hello__StSeq (); C = 12345; Hello__LdSeq ();
    ck (&f, 1 + 3 * i, C == v[i]);
    B = 7; Hello__SwSeq ();
    ck (&f, 2 + 3 * i, C == v[i]);
    ck (&f, 3 + 3 * i, get () == 7);
  }
  return f;
}
static int T3 (void) {
  int f = 0;
  for (int k = 0; k <= 4; k++) {
    set (7); B = 9 + k; C = 0; do_sw (k);
    ck (&f, 1 + 2 * k, C == 7);
    ck (&f, 2 + 2 * k, get () == 9 + k);
  }
  return f;
}
static int T4 (void) {
  int f = 0;
  for (int k = 0; k <= 4; k++) {
    set (5); E = 5; B = 6; OK = 0; do_cs (k);
    ck (&f, 1 + 6 * k, OK); ck (&f, 2 + 6 * k, get () == 6); ck (&f, 3 + 6 * k, E == 5);
    set (5); E = 4; B = 6; OK = 1; do_cs (k);
    ck (&f, 4 + 6 * k, !OK); ck (&f, 5 + 6 * k, get () == 5); ck (&f, 6 + 6 * k, E == 5);
  }
  return f;
}
static int T5 (void) {
  int f = 0;
  for (int k = 0; k <= 2; k++) {
    set (10); C = 0; do_fi (k); ck (&f, 1 + 4 * k, C == 10); ck (&f, 2 + 4 * k, get () == 11);
    set (10); C = 0; do_fd (k); ck (&f, 3 + 4 * k, C == 10); ck (&f, 4 + 4 * k, get () == 9);
  }
  return f;
}
static int T6 (void) {
  int f = 0;
  for (int k = 0; k <= 2; k++) {
    set (0xF0F0); B = 0x0FF0; C = 0; do_fo (k); ck (&f, 1 + 6 * k, C == 0xF0F0); ck (&f, 2 + 6 * k, get () == 0xFFF0);
    set (0xF0F0); B = 0x0FF0; C = 0; do_fa (k); ck (&f, 3 + 6 * k, C == 0xF0F0); ck (&f, 4 + 6 * k, get () == 0x00F0);
    set (0xF0F0); B = 0x0FF0; C = 0; do_fx (k); ck (&f, 5 + 6 * k, C == 0xF0F0); ck (&f, 6 + 6 * k, get () == 0xFF00);
  }
  set (0); B = FIRST_; Hello__FoSeq (); ck (&f, 19, get () == FIRST_);
  B = -1; Hello__FaSeq (); ck (&f, 20, get () == FIRST_);
  B = FIRST_; Hello__FxSeq (); ck (&f, 21, get () == 0);
  return f;
}
static int T7 (void) {
  int f = 0;
  set (10); C = 0; Hello__FiN (5);  ck (&f, 1, C == 10); ck (&f, 2, get () == 15);
  Hello__FiN (-3);                  ck (&f, 3, C == 15); ck (&f, 4, get () == 12);
  Hello__FdN (4);                   ck (&f, 5, C == 12); ck (&f, 6, get () == 8);
  Hello__FdN (-5);                  ck (&f, 7, C == 8);  ck (&f, 8, get () == 13);
  set (LAST_);  Hello__FiN (1);     ck (&f, 9, C == LAST_);   ck (&f, 10, get () == FIRST_);
  set (FIRST_); Hello__FdN (1);     ck (&f, 11, C == FIRST_); ck (&f, 12, get () == LAST_);
  set (LAST_);  Hello__FiSeq ();    ck (&f, 13, get () == FIRST_);
  return f;
}
static int T8 (void) {
  int f = 0;
  for (int i = 0; i <= 3; i++) ST (Arr[i], 100 + i);
  Idx = 1; C = 0; Hello__FiIx ();
  ck (&f, 1, C == 101); ck (&f, 2, LD (Arr[0]) == 100); ck (&f, 3, LD (Arr[1]) == 102);
  ck (&f, 4, LD (Arr[2]) == 102); ck (&f, 5, LD (Arr[3]) == 103);
  Idx = 3; E = 103; B = 500; OK = 0; Hello__CsIx ();
  ck (&f, 6, OK); ck (&f, 7, LD (Arr[3]) == 500); ck (&f, 8, LD (Arr[2]) == 102);
  R.pad = 111; R.tail = 222; ST (R.f, 333); C = 0; Hello__FiFd ();
  ck (&f, 9, C == 333); ck (&f, 10, LD (R.f) == 334); ck (&f, 11, R.pad == 111); ck (&f, 12, R.tail == 222);
  E = 334; B = 1; OK = 0; Hello__CsFd ();
  ck (&f, 13, OK); ck (&f, 14, LD (R.f) == 1); ck (&f, 15, R.pad == 111); ck (&f, 16, R.tail == 222);
  set (1); ST (A2, 2); Hello__FiGl ();
  ck (&f, 17, LD (A2) == 2); ck (&f, 18, get () == 2);
  return f;
}
#define FORM(F, X) \
  ST (X, 41); C = 0; Hello__Fi##F (); \
  ck (&f, ++n, C == 41); ck (&f, ++n, LD (X) == 42); \
  E = 42; B = 50; OK = 0; Hello__Cs##F (); \
  ck (&f, ++n, OK); ck (&f, ++n, LD (X) == 50); \
  E = 1; B = 51; OK = 1; Hello__Cs##F (); \
  ck (&f, ++n, !OK); ck (&f, ++n, E == 50); ck (&f, ++n, LD (X) == 50); \
  B = 60; Hello__St##F (); ck (&f, ++n, LD (X) == 60); \
  C = 0; Hello__Ld##F (); ck (&f, ++n, C == 60);
#define PFORM(X) \
  ST (X, 41); C = 0; Hello__FiPm (&(X)); \
  ck (&f, ++n, C == 41); ck (&f, ++n, LD (X) == 42); \
  E = 42; B = 50; OK = 0; Hello__CsPm (&(X)); \
  ck (&f, ++n, OK); ck (&f, ++n, LD (X) == 50); \
  B = 60; Hello__StPm (&(X)); ck (&f, ++n, LD (X) == 60); \
  C = 0; Hello__LdPm (&(X)); ck (&f, ++n, C == 60);
static int T9 (void) {
  int f = 0, n = 0;
  Idx = 2; P = &A2;
  FORM (Gl, A) FORM (Fd, R.f) FORM (Ix, Arr[Idx]) FORM (Pt, *P)
  PFORM (A) PFORM (R.f) PFORM (Arr[3])
  C = 0; B = 0; Hello__FiLc (); ck (&f, ++n, C == 41); ck (&f, ++n, B == 42);
  OK = 0; B = 0; Hello__CsLc (); ck (&f, ++n, OK); ck (&f, ++n, B == 9);
  B = 0; Hello__StLc (); ck (&f, ++n, B == 77);
  C = 0; Hello__LdLc (); ck (&f, ++n, C == 88);
  return f;
}
static int T10 (void) {
  int f = 0, x, y;
  set (1); ST (Arr[0], 10); ST (A2, 5);
  x = FETCHINC (A, 1) + FETCHINC (Arr[0], 1) * 3 - LD (A2);
  ck (&f, 1, x == 26); ck (&f, 2, get () == 2); ck (&f, 3, LD (Arr[0]) == 11);
  set (2); if (FETCHINC (A, 1) == 2) y = 1; else y = 0;
  ck (&f, 4, y == 1); ck (&f, 5, get () == 3);
  set (3); E = 4;
  if (!__atomic_compare_exchange_n (&A, &E, 9, 0, SEQ, SEQ)) y = E; else y = -1;
  ck (&f, 6, y == 3); ck (&f, 7, get () == 3);
  set (3); E = 3;
  OK = __atomic_compare_exchange_n (&A, &E, 9, 0, SEQ, SEQ) && (LD (A) == 9);
  ck (&f, 8, OK);
  ST (Arr[1], 7); ST (A, FETCHINC (Arr[1], 1) + 1000);
  ck (&f, 9, get () == 1007); ck (&f, 10, LD (Arr[1]) == 8);
  set (10); ST (A2, 3); x = FETCHINC (A, FETCHINC (A2, 1));
  ck (&f, 11, x == 10); ck (&f, 12, get () == 13); ck (&f, 13, LD (A2) == 4);
  return f;
}
static void cas_add (int n) { int e = __atomic_load_n (&A, RLX); while (!__atomic_compare_exchange_n (&A, &e, e + n, 0, SEQ, SEQ)) { } }
static void cas_add_stale (int n) { int e = __atomic_load_n (&A, RLX) + 1; while (!__atomic_compare_exchange_n (&A, &e, e + n, 0, SEQ, SEQ)) { } }
static int T11 (void) {
  int f = 0;
  set (0); for (int i = 1; i <= 1000; i++) cas_add (1);
  ck (&f, 1, get () == 1000);
  cas_add (-1000); ck (&f, 2, get () == 0);
  set (5); cas_add_stale (2); ck (&f, 3, get () == 7);
  set (0); G1 = 0;
  ck (&f, 4, Hello__TryLock ()); ck (&f, 5, get () == 1);
  ck (&f, 6, !Hello__TryLock ()); ck (&f, 7, E == 1);
  Hello__Unlock (); ck (&f, 8, get () == 0); ck (&f, 9, G1 == 1);
  Hello__Lock (); ck (&f, 10, get () == 1);
  set (0); G1 = 0; C = 0; Hello__MpCons (); ck (&f, 11, C == -1);
  Hello__MpProd (); ck (&f, 12, get () == 1);
  Hello__MpCons (); ck (&f, 13, C == 42);
  C = 0; Hello__SpinAcq (); ck (&f, 14, C == 42);
  return f;
}
static int fence_live (int x, int y) { int z = x + y; Hello__FnSeq (); Hello__FnAcq (); return z * 2 + x; }
static int T12 (void) {
  int f = 0;
  set (5); G1 = 77;
  Hello__FnRlx (); Hello__FnRel (); Hello__FnAcq (); Hello__FnAcR (); Hello__FnSeq ();
  ck (&f, 1, G1 == 77); ck (&f, 2, get () == 5); ck (&f, 3, fence_live (3, 4) == 17);
  return f;
}
static int T13 (void) { int f = 0; ck (&f, 1, __atomic_is_lock_free (4, 0)); return f; }

static void report (int n, int f) { if (f == 0) printf ("T%d:Y\n", n); else printf ("T%d:N%d\n", n, f); }
int main (void) {
  report (1, T1 ()); report (2, T2 ()); report (3, T3 ()); report (4, T4 ()); report (5, T5 ());
  report (6, T6 ()); report (7, T7 ()); report (8, T8 ()); report (9, T9 ()); report (10, T10 ());
  report (11, T11 ()); report (12, T12 ()); report (13, T13 ());
  printf ("DONE\n");
  return 0;
}
