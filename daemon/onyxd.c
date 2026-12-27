#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/select.h>
#include <sys/_select.h>
#include <sys/un.h>
#include <unistd.h>

void ox_set_name(const char *name);
int ox_session(int client, int bursts);
int ox_quit_requested(void);
void ox_restore_all(void);

static int listen_fd = -1;

static void on_stop(int sig)
{
	(void)sig;
	if (listen_fd >= 0) close(listen_fd);
	unlink("/var/run/onyx.sock");
	_exit(0);
}

static void take_preface(int fd)
{
	char buf[256];
	char line[128];
	int n, i, acc = 0;
	fd_set fds;
	struct timeval tv;
	FD_ZERO(&fds);
	FD_SET(fd, &fds);
	tv.tv_sec = 0;
	tv.tv_usec = 400000;
	if (select(fd + 1, &fds, NULL, NULL, &tv) <= 0) return;
	n = (int)read(fd, buf, sizeof(buf));
	if (n <= 0) return;
	for (i = 0; i < n; i++) {
		if (buf[i] == '\n' || acc >= (int)sizeof(line) - 1) {
			line[acc] = 0;
			if (strncmp(line, "name ", 5) == 0) ox_set_name(line + 5);
			acc = 0;
		} else {
			line[acc++] = buf[i];
		}
	}
}

int main(void)
{
	struct sockaddr_un addr;
	signal(SIGPIPE, SIG_IGN);
	signal(SIGTERM, on_stop);
	signal(SIGINT, on_stop);
	signal(SIGHUP, SIG_IGN);
	ox_restore_all();
	unlink("/var/run/onyx.sock");
	listen_fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (listen_fd < 0) return 1;
	memset(&addr, 0, sizeof(addr));
	addr.sun_family = AF_UNIX;
	strncpy(addr.sun_path, "/var/run/onyx.sock", sizeof(addr.sun_path) - 1);
	if (bind(listen_fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) return 1;
	chmod("/var/run/onyx.sock", 0666);
	listen(listen_fd, 1);
	printf("onyxd listening\n");
	fflush(stdout);
	for (;;) {
		int client = accept(listen_fd, NULL, NULL);
		if (client < 0) {
			if (errno == EINTR) continue;
			break;
		}
		take_preface(client);
		ox_session(client, 0);
		close(client);
		if (ox_quit_requested()) break;
	}
	return 0;
}
