/*
 * POSIX functions that GNU diffutils needs and wasi-libc does not provide.
 *
 * A Lodebear WASI guest cannot start a shell or another program.
 */

#include <errno.h>
#include <stdio.h>

/* diff starts the pr program with popen() for --paginate. The build gives diff
 * an empty name for that program, so diff rejects the option and never comes
 * here. The functions exist for the linker and fail when a program calls them. */
FILE *popen(const char *command, const char *mode) {
	(void)command;
	(void)mode;
	errno = ENOSYS;
	return NULL;
}

int pclose(FILE *stream) {
	(void)stream;
	errno = ECHILD;
	return -1;
}
