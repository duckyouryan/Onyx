#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/_select.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

typedef mach_port_t io_object_t;
typedef io_object_t io_registry_entry_t;
typedef char io_name_t[128];

kern_return_t IOMasterPort(mach_port_t bootstrapPort, mach_port_t *masterPort);
CFMutableDictionaryRef IOServiceNameMatching(const char *name);
io_object_t IOServiceGetMatchingService(mach_port_t masterPort, CFDictionaryRef matching);
CFTypeRef IORegistryEntrySearchCFProperty(io_object_t entry, const io_name_t plane, CFStringRef key, CFAllocatorRef allocator, uint32_t options);
kern_return_t IOObjectRelease(io_object_t object);

#define kIORegistryIterateRecursively 1
#define PF_NETGRAPH 32
#define NG_CONTROL 2
#define SOCK_IOCTL_VAL 0xC0644E03u

#ifdef __LP64__
#define GETSOCKOPT_VAL 0x40487413
#define SETSOCKOPT_VAL 0x80487414
#else
#define GETSOCKOPT_VAL 0x402C7413
#define SETSOCKOPT_VAL 0x802C7414
#endif

struct sockaddr_ng {
	uint8_t sg_len;
	uint8_t sg_family;
	uint16_t sg_subtype;
	uint32_t sg_node;
	uint32_t sg_null;
	uint8_t sg_dummy[20];
};

static const char *jobs[] = {
	"/System/Library/LaunchDaemons/com.apple.BTServer.plist",
	"/System/Library/LaunchDaemons/com.apple.BTServer.le.plist",
	"/System/Library/LaunchDaemons/com.apple.BTServer.avrcp.plist",
	"/System/Library/LaunchDaemons/com.apple.BTServer.map.plist",
	"/System/Library/LaunchDaemons/com.apple.BTServer.pbap.plist",
	"/System/Library/LaunchDaemons/com.apple.BTLEServer.plist",
	"/System/Library/LaunchDaemons/com.apple.bluetoothd.plist",
	"/System/Library/LaunchDaemons/com.apple.BlueTool.plist",
};
#define NJOBS (sizeof(jobs) / sizeof(jobs[0]))
static int unloaded[NJOBS];
static int restored;
static uint8_t mac[6];
static int have_mac;
static uint32_t speed = 3000000;

static void log_hex(const char *label, const uint8_t *data, int len)
{
	int i;
	printf("%s (%d):", label, len);
	for (i = 0; i < len; i++) printf(" %02x", data[i]);
	printf("\n");
	fflush(stdout);
}

static int run(const char *cmd)
{
	pid_t pid;
	int status = -1;
	printf("$ %s\n", cmd);
	fflush(stdout);
	pid = fork();
	if (pid < 0) return -1;
	if (pid == 0) {
		execl("/bin/sh", "sh", "-c", cmd, (char *)0);
		_exit(127);
	}
	waitpid(pid, &status, 0);
	printf("  -> %d\n", status);
	fflush(stdout);
	return status;
}

static void restore_jobs(void)
{
	int i;
	if (restored) return;
	restored = 1;
	for (i = (int)NJOBS - 1; i >= 0; i--) {
		char cmd[192];
		if (!unloaded[i]) continue;
		snprintf(cmd, sizeof(cmd), "launchctl load %s", jobs[i]);
		run(cmd);
		unloaded[i] = 0;
	}
}

static void on_signal(int sig)
{
	int i;
	(void)sig;
	for (i = 3; i < 64; i++) close(i);
	execl("/bin/sh", "sh", "/var/root/onyx-rollback.sh", "now", (char *)0);
	_exit(128);
}

static void read_registry(void)
{
	mach_port_t master = MACH_PORT_NULL;
	io_object_t service;
	CFTypeRef ref;
	IOMasterPort(MACH_PORT_NULL, &master);
	service = IOServiceGetMatchingService(master, IOServiceNameMatching("bluetooth"));
	if (!service) {
		printf("IORegistry: no bluetooth node\n");
		return;
	}
	ref = IORegistryEntrySearchCFProperty(service, "IODeviceTree", CFSTR("local-mac-address"), kCFAllocatorDefault, kIORegistryIterateRecursively);
	if (ref && CFGetTypeID(ref) == CFDataGetTypeID() && CFDataGetLength((CFDataRef)ref) >= 6) {
		CFDataGetBytes((CFDataRef)ref, CFRangeMake(0, 6), mac);
		have_mac = 1;
		printf("BD_ADDR %02x:%02x:%02x:%02x:%02x:%02x\n", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
	}
	if (ref) CFRelease(ref);
	ref = IORegistryEntrySearchCFProperty(service, "IODeviceTree", CFSTR("transport-speed"), kCFAllocatorDefault, kIORegistryIterateRecursively);
	if (ref && CFGetTypeID(ref) == CFDataGetTypeID() && CFDataGetLength((CFDataRef)ref) >= 4) {
		uint32_t value = 0;
		CFDataGetBytes((CFDataRef)ref, CFRangeMake(0, 4), (uint8_t *)&value);
		if (value) speed = value;
	}
	if (ref) CFRelease(ref);
	IOObjectRelease(service);
	printf("transport-speed %u\n", speed);
	fflush(stdout);
}

static void stop_stack(void)
{
	unsigned i;
	for (i = 0; i < NJOBS; i++) {
		char cmd[192];
		if (access(jobs[i], R_OK) != 0) continue;
		snprintf(cmd, sizeof(cmd), "launchctl unload %s", jobs[i]);
		run(cmd);
		unloaded[i] = 1;
	}
	run("killall -9 BlueTool >/dev/null 2>&1");
	run("killall -9 BTServer >/dev/null 2>&1");
	run("killall -9 BTLEServer >/dev/null 2>&1");
	run("killall -9 BTAvrcp >/dev/null 2>&1");
	run("killall -9 BTMap >/dev/null 2>&1");
	run("killall -9 BTPbap >/dev/null 2>&1");
	run("killall -9 bluetoothd >/dev/null 2>&1");
	sleep(1);
}

static int bluetool_script(void)
{
	int inpipe[2];
	int outpipe[2];
	pid_t pid;
	FILE *to;
	char line[256];
	if (pipe(inpipe) != 0 || pipe(outpipe) != 0) return -1;
	pid = fork();
	if (pid < 0) return -1;
	if (pid == 0) {
		dup2(inpipe[0], 0);
		dup2(outpipe[1], 1);
		dup2(outpipe[1], 2);
		close(inpipe[0]);
		close(inpipe[1]);
		close(outpipe[0]);
		close(outpipe[1]);
		execl("/usr/sbin/BlueTool", "BlueTool", (char *)0);
		_exit(127);
	}
	close(inpipe[0]);
	close(outpipe[1]);
	to = fdopen(inpipe[1], "w");
	if (!to) return -1;
	setvbuf(to, NULL, _IONBF, 0);
	fputs("device -D -S\n", to);
	fputs("wake on\n", to);
	if (have_mac) {
		fprintf(to, "bcm -a %02x:%02x:%02x:%02x:%02x:%02x\n", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
	}
	fputs("bcm -s 0x01,0x00,0x00,0x01,0x01,0x00,0x01,0x00,0x00,0x00,0x00,0x01\n", to);
	fputs("msleep 50\n", to);
	fputs("wake off\n", to);
	fputs("quit\n", to);
	fclose(to);
	while (1) {
		ssize_t n = read(outpipe[0], line, sizeof(line) - 1);
		if (n <= 0) break;
		line[n] = 0;
		fputs(line, stdout);
	}
	close(outpipe[0]);
	printf("BlueTool interactive done\n");
	fflush(stdout);
	return 0;
}

static int open_uart(void)
{
	int fd;
	struct { uint32_t result; char name[96]; } arg;
	struct sockaddr_ng addr;
	struct termios toptions;
	socklen_t len = sizeof(toptions);
	fd = socket(PF_NETGRAPH, SOCK_STREAM, NG_CONTROL);
	if (fd < 0) {
		printf("socket: %s\n", strerror(errno));
		return -1;
	}
	memset(&arg, 0, sizeof(arg));
	strcpy(arg.name, "com.apple.uart.bluetooth");
	if (ioctl(fd, SOCK_IOCTL_VAL, &arg) != 0) {
		printf("ioctl: %s\n", strerror(errno));
		close(fd);
		return -1;
	}
	printf("netgraph node %u\n", arg.result);
	memset(&addr, 0, sizeof(addr));
	addr.sg_len = sizeof(addr);
	addr.sg_family = PF_NETGRAPH;
	addr.sg_subtype = 0x02;
	addr.sg_node = arg.result;
	if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
		printf("connect: %s\n", strerror(errno));
		close(fd);
		return -1;
	}
	if (getsockopt(fd, SO_ACCEPTCONN, GETSOCKOPT_VAL, &toptions, &len) != 0) {
		printf("getsockopt: %s\n", strerror(errno));
		close(fd);
		return -1;
	}
	cfmakeraw(&toptions);
	cfsetspeed(&toptions, (speed_t)speed);
	toptions.c_iflag |= IGNPAR;
	toptions.c_cflag = 0x00038b00;
	if (setsockopt(fd, SO_ACCEPTCONN, SETSOCKOPT_VAL, &toptions, len) != 0) {
		printf("setsockopt: %s\n", strerror(errno));
		close(fd);
		return -1;
	}
	return fd;
}

static int read_event(int fd, uint8_t *buf, int cap, int timeout_ms)
{
	fd_set fds;
	struct timeval tv;
	int got = 0;
	while (got < cap) {
		int n;
		FD_ZERO(&fds);
		FD_SET(fd, &fds);
		tv.tv_sec = timeout_ms / 1000;
		tv.tv_usec = (timeout_ms % 1000) * 1000;
		if (select(fd + 1, &fds, NULL, NULL, &tv) <= 0) break;
		n = (int)read(fd, buf + got, (size_t)(cap - got));
		if (n <= 0) break;
		got += n;
		if (got >= 3 && buf[0] == 0x04 && got >= 3 + buf[2]) break;
	}
	return got;
}

static int hci_cmd(int fd, const uint8_t *frame, int len, const char *name)
{
	uint8_t buf[64];
	int n;
	if (write(fd, frame, (size_t)len) != len) {
		printf("%s write: %s\n", name, strerror(errno));
		return -1;
	}
	n = read_event(fd, buf, (int)sizeof(buf), 3000);
	log_hex(name, buf, n);
	return n;
}

int main(void)
{
	int wake = -1;
	int fd = -1;
	static const uint8_t reset[] = { 0x01, 0x03, 0x0c, 0x00 };
	static const uint8_t version[] = { 0x01, 0x01, 0x10, 0x00 };
	static const uint8_t addr[] = { 0x01, 0x09, 0x10, 0x00 };
	setvbuf(stdout, NULL, _IOLBF, 0);
	signal(SIGALRM, on_signal);
	signal(SIGTERM, on_signal);
	signal(SIGHUP, on_signal);
	alarm(70);
	printf("onyx-hci start\n");
	read_registry();
	stop_stack();
	run("/usr/sbin/BlueTool -F boot");
	run("/usr/sbin/BlueTool -F init");
	bluetool_script();
	wake = open("/dev/btwake", O_RDWR);
	printf("btwake %d\n", wake);
	if (wake >= 0) usleep(10000);
	fd = open_uart();
	printf("uart fd %d\n", fd);
	if (fd >= 0) {
		hci_cmd(fd, reset, (int)sizeof(reset), "reset");
		usleep(200000);
		hci_cmd(fd, version, (int)sizeof(version), "version");
		hci_cmd(fd, addr, (int)sizeof(addr), "bd_addr");
		close(fd);
	}
	if (wake >= 0) close(wake);
	restore_jobs();
	run("launchctl unload /var/root/com.fuckyouryan.onyx.rollback.plist");
	printf("onyx-hci done\n");
	return fd >= 0 ? 0 : 1;
}
