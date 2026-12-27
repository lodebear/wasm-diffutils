/* sys/wait.h for WASI: wasi-libc does not install this header, because a WASI
 * guest has no child processes. The gnulib header of the same name includes it
 * and adds the macros for the status of a process. */
#ifndef LODEBEAR_WASI_SYS_WAIT_H
#define LODEBEAR_WASI_SYS_WAIT_H

#include <sys/types.h>

#endif
