/* Copyright (C) 1990, Digital Equipment Corporation.         */
/* All rights reserved.                                       */
/* See the file COPYRIGHT for a full description.             */

#ifndef INCLUDED_M3CORE_H
#include "m3core.h"
#endif

#undef M3MODULE /* Support concatenating multiple .c files. */
#define M3MODULE Uuio

#ifdef __wasi__
/* On WASI the host ignores O_NONBLOCK on stdio, and a read or write on a pipe or
 * file can block inside the host for as long as the other end takes. A thread blocked
 * there is still vigilant, so a stop-the-world would wait for it. Every read and
 * write is therefore a safe region (nthr.c): the thread is deferred while the host
 * call lasts. errno is saved across nthr_safe_end, which may run other code. */
#include <errno.h>
/* The token is an nthr recce_t. It is declared int here so that m3core need not
 * include nthr.h; the two have the same size and calling convention. */
extern int  nthr_safe_begin (void);
extern void nthr_safe_end (int incoming);
#endif

M3_NO_INLINE // because alloca
ssize_t
__cdecl
Uuio__write (int fd, const void* buf, size_t n)
{
    ssize_t result;

    Scheduler__DisableSwitching ();
#ifdef _WIN32
    result = _write (fd, buf, n);
#else
#ifdef __wasi__
    {
        int e;
        int safe = nthr_safe_begin ();
        result = write (fd, buf, n);
        e = errno;
        nthr_safe_end (safe);
        errno = e;
    }
#else
    result = write (fd, buf, n);
#endif
    if (m3core_trace.s.write)
    {
        char* buf = (char*)alloca (256);
	int maxlen = 256;
        int len = snprintf (buf, maxlen, "write (fd:%d, buf:%p, n:%ld):%ld\n", fd, buf, (long)n, (long)result);
        write (1, buf, len);
    }
#endif
    Scheduler__EnableSwitching ();
    return result;
}

#ifdef __wasi__
ssize_t
__cdecl
Uuio__read (int fd, void* buf, size_t n)
{
    ssize_t result;
    int e;
    int safe = nthr_safe_begin ();
    result = read (fd, buf, n);
    e = errno;
    nthr_safe_end (safe);
    errno = e;
    return result;
}
#else
M3WRAP3_(ssize_t, read, int, void*, size_t)
#endif
