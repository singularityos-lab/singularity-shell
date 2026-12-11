#define _GNU_SOURCE

#include <fcntl.h>
#include <malloc.h>
#include <unistd.h>

extern void g_thread_pool_set_max_unused_threads(int max_threads);

void
singularity_shell_cap_arenas(void)
{
	mallopt(M_ARENA_MAX, 2);
	g_thread_pool_set_max_unused_threads(2);
}

int
singularity_shell_redirect_output(const char *path)
{
	int handle = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);

	if (handle < 0)
		return -1;
	dup2(handle, STDOUT_FILENO);
	dup2(handle, STDERR_FILENO);
	close(handle);
	return 0;
}
