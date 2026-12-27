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

static int hci_fd = -1;
static int wake_fd = -1;
static uint16_t acl_mtu = 27;
static uint16_t con_handle;
static int connected;
static int encrypted;
static uint8_t peer[6];
static int have_peer;
static uint8_t link_key[16];
static uint8_t link_key_type;
static int sent_test;
static int reports_sent;
static int report_ticks;
static uint16_t cmd_done;
static int cmd_status = -1;
static int client_fd = -1;
static int test_bursts = 1;
static volatile sig_atomic_t session_stop;
static volatile sig_atomic_t quit_requested;
static int acl_in_flight;
static int mouse_x, mouse_y, mouse_wheel, mouse_pan;
static uint8_t mouse_buttons;
static char client_acc[256];
static int client_acc_n;
static char device_name[32] = "Onyx";

#define CH_MAX 6
struct ch {
	int used;
	uint16_t psm;
	uint16_t local;
	uint16_t remote;
	uint16_t mtu;
	int conf_req_sent;
	int conf_rsp_got;
	int conf_req_got;
	int conf_rsp_sent;
	int open;
};
static struct ch channels[CH_MAX];
static uint16_t next_cid = 0x40;
static uint8_t rxbuf[8192];
static int rxlen;
static uint8_t acl_asm[2048];
static int acl_asm_len;
static int acl_asm_need;
static uint8_t sdp_record[700];
static int sdp_record_len;
static const uint8_t *hid_desc;
static int hid_desc_len;

static const uint8_t kbd_desc[] = {
	0x05, 0x01, 0x09, 0x06, 0xa1, 0x01, 0x85, 0x01,
	0x75, 0x01, 0x95, 0x08, 0x05, 0x07, 0x19, 0xe0, 0x29, 0xe7, 0x15, 0x00, 0x25, 0x01, 0x81, 0x02,
	0x75, 0x01, 0x95, 0x08, 0x81, 0x03,
	0x95, 0x05, 0x75, 0x01, 0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x91, 0x02,
	0x95, 0x01, 0x75, 0x03, 0x91, 0x03,
	0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0xff, 0x05, 0x07, 0x19, 0x00, 0x29, 0xff, 0x81, 0x00,
	0xc0
};
static const uint8_t mouse_desc[] = {
	0x05, 0x01, 0x09, 0x02, 0xa1, 0x01, 0x85, 0x02, 0x09, 0x01, 0xa1, 0x00,
	0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x03, 0x81, 0x02,
	0x75, 0x05, 0x95, 0x01, 0x81, 0x03,
	0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7f, 0x75, 0x08, 0x95, 0x03, 0x81, 0x06,
	0x05, 0x0c, 0x0a, 0x38, 0x02, 0x15, 0x81, 0x25, 0x7f, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,
	0xc0, 0xc0
};
static const uint8_t cons_desc[] = {
	0x05, 0x0c, 0x09, 0x01, 0xa1, 0x01, 0x85, 0x03,
	0x15, 0x00, 0x26, 0xff, 0x03, 0x19, 0x00, 0x2a, 0xff, 0x03, 0x75, 0x10, 0x95, 0x01, 0x81, 0x00,
	0xc0,
	0x05, 0x01, 0x09, 0x80, 0xa1, 0x01, 0x85, 0x04,
	0x15, 0x00, 0x25, 0x01, 0x09, 0x82, 0x75, 0x01, 0x95, 0x01, 0x81, 0x02,
	0x75, 0x07, 0x81, 0x03,
	0xc0
};

static void ox_status(const char *line);

static void log_hex(const char *label, const uint8_t *data, int len)
{
	int i;
	printf("%s (%d):", label, len);
	for (i = 0; i < len && i < 48; i++) printf(" %02x", data[i]);
	if (len > 48) printf(" ...");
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
	if (hci_fd >= 0) {
		close(hci_fd);
		hci_fd = -1;
	}
	if (wake_fd >= 0) {
		close(wake_fd);
		wake_fd = -1;
	}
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
	if (sig != SIGALRM) quit_requested = 1;
	session_stop = 1;
}

static void on_crash(int sig)
{
	if (hci_fd >= 0) {
		uint8_t drop[7] = { 0x01, 0x06, 0x04, 0x03, 0, 0, 0x13 };
		uint8_t reset[4] = { 0x01, 0x03, 0x0c, 0x00 };
		drop[4] = (uint8_t)con_handle;
		drop[5] = (uint8_t)(con_handle >> 8);
		if (connected) write(hci_fd, drop, sizeof(drop));
		usleep(200000);
		write(hci_fd, reset, sizeof(reset));
	}
	signal(sig, SIG_DFL);
	raise(sig);
}

int ox_quit_requested(void)
{
	return quit_requested;
}

void ox_restore_all(void)
{
	int i;
	for (i = (int)NJOBS - 1; i >= 0; i--) {
		char cmd[192];
		if (access(jobs[i], R_OK) != 0) continue;
		snprintf(cmd, sizeof(cmd), "launchctl load %s", jobs[i]);
		run(cmd);
	}
}

static void read_registry(void)
{
	mach_port_t master = MACH_PORT_NULL;
	io_object_t service;
	CFTypeRef ref;
	IOMasterPort(MACH_PORT_NULL, &master);
	service = IOServiceGetMatchingService(master, IOServiceNameMatching("bluetooth"));
	if (!service) return;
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
	fflush(stdout);
}

#define KEY_FILE "/var/root/onyx-linkkey"
#define KEY_SIZE 23

static int find_key(const uint8_t *addr)
{
	uint8_t rec[KEY_SIZE];
	int found = 0;
	int fd = open(KEY_FILE, O_RDONLY);
	if (fd < 0) return 0;
	while (!found && read(fd, rec, KEY_SIZE) == KEY_SIZE) {
		if (memcmp(rec, addr, 6) != 0) continue;
		memcpy(link_key, rec + 6, 16);
		link_key_type = rec[22];
		found = 1;
	}
	close(fd);
	return found;
}

static void save_key(const uint8_t *addr)
{
	uint8_t rec[KEY_SIZE];
	long pos = 0;
	int fd = open(KEY_FILE, O_RDWR | O_CREAT, 0600);
	if (fd < 0) return;
	while (read(fd, rec, KEY_SIZE) == KEY_SIZE && memcmp(rec, addr, 6) != 0) pos += KEY_SIZE;
	memcpy(rec, addr, 6);
	memcpy(rec + 6, link_key, 16);
	rec[22] = link_key_type;
	lseek(fd, pos, SEEK_SET);
	write(fd, rec, KEY_SIZE);
	close(fd);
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
	int inpipe[2], outpipe[2];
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
		close(inpipe[0]); close(inpipe[1]); close(outpipe[0]); close(outpipe[1]);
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
	if (have_mac) fprintf(to, "bcm -a %02x:%02x:%02x:%02x:%02x:%02x\n", mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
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
	if (fd < 0) return -1;
	memset(&arg, 0, sizeof(arg));
	strcpy(arg.name, "com.apple.uart.bluetooth");
	if (ioctl(fd, SOCK_IOCTL_VAL, &arg) != 0) { close(fd); return -1; }
	memset(&addr, 0, sizeof(addr));
	addr.sg_len = sizeof(addr);
	addr.sg_family = PF_NETGRAPH;
	addr.sg_subtype = 0x02;
	addr.sg_node = arg.result;
	if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) { close(fd); return -1; }
	if (getsockopt(fd, SO_ACCEPTCONN, GETSOCKOPT_VAL, &toptions, &len) != 0) { close(fd); return -1; }
	cfmakeraw(&toptions);
	cfsetspeed(&toptions, (speed_t)speed);
	toptions.c_iflag |= IGNPAR;
	toptions.c_cflag = 0x00038b00;
	if (setsockopt(fd, SO_ACCEPTCONN, SETSOCKOPT_VAL, &toptions, len) != 0) { close(fd); return -1; }
	return fd;
}

static int write_all(const uint8_t *p, int n)
{
	while (n > 0) {
		ssize_t w = write(hci_fd, p, (size_t)n);
		if (w < 0) {
			if (errno == EINTR) continue;
			return -1;
		}
		p += w;
		n -= (int)w;
	}
	return 0;
}

static int hci_cmd(uint16_t opcode, const uint8_t *param, int plen)
{
	uint8_t frame[280];
	frame[0] = 0x01;
	frame[1] = (uint8_t)opcode;
	frame[2] = (uint8_t)(opcode >> 8);
	frame[3] = (uint8_t)plen;
	if (plen) memcpy(frame + 4, param, (size_t)plen);
	printf("cmd %04x\n", opcode);
	fflush(stdout);
	return write_all(frame, 4 + plen);
}

static int send_acl(uint16_t cid, const uint8_t *data, int len)
{
	uint8_t pdu[1200];
	int total, off, first;
	if (len + 4 > (int)sizeof(pdu) || !connected) return -1;
	pdu[0] = (uint8_t)len;
	pdu[1] = (uint8_t)(len >> 8);
	pdu[2] = (uint8_t)cid;
	pdu[3] = (uint8_t)(cid >> 8);
	if (len) memcpy(pdu + 4, data, (size_t)len);
	total = len + 4;
	off = 0;
	first = 1;
	while (off < total) {
		int chunk = total - off;
		uint8_t pkt[280];
		uint16_t h;
		if (chunk > (int)acl_mtu) chunk = (int)acl_mtu;
		if (chunk > 200) chunk = 200;
		h = (uint16_t)(con_handle | (first ? 0x2000 : 0x1000));
		pkt[0] = 0x02;
		pkt[1] = (uint8_t)h;
		pkt[2] = (uint8_t)(h >> 8);
		pkt[3] = (uint8_t)chunk;
		pkt[4] = (uint8_t)(chunk >> 8);
		memcpy(pkt + 5, pdu + off, (size_t)chunk);
		if (write_all(pkt, 5 + chunk) != 0) return -1;
		off += chunk;
		first = 0;
		acl_in_flight++;
	}
	return 0;
}

static struct ch *ch_by_local(uint16_t cid)
{
	int i;
	for (i = 0; i < CH_MAX; i++) if (channels[i].used && channels[i].local == cid) return &channels[i];
	return NULL;
}

static struct ch *ch_alloc(uint16_t psm, uint16_t remote)
{
	int i;
	struct ch *c;
	for (i = 0; i < CH_MAX; i++) if (!channels[i].used) break;
	if (i == CH_MAX) return NULL;
	c = &channels[i];
	memset(c, 0, sizeof(*c));
	c->used = 1;
	c->psm = psm;
	c->remote = remote;
	c->local = next_cid++;
	c->mtu = 672;
	return c;
}

static void sig_send(uint8_t code, uint8_t ident, const uint8_t *payload, int plen)
{
	uint8_t buf[64];
	buf[0] = code;
	buf[1] = ident;
	buf[2] = (uint8_t)plen;
	buf[3] = (uint8_t)(plen >> 8);
	if (plen) memcpy(buf + 4, payload, (size_t)plen);
	send_acl(0x0001, buf, 4 + plen);
}

static void send_config_req(struct ch *c)
{
	uint8_t opt[4];
	uint8_t payload[8];
	opt[0] = 0x01;
	opt[1] = 0x02;
	opt[2] = 0x00;
	opt[3] = 0x02;
	payload[0] = (uint8_t)c->remote;
	payload[1] = (uint8_t)(c->remote >> 8);
	payload[2] = 0;
	payload[3] = 0;
	memcpy(payload + 4, opt, 4);
	sig_send(0x04, 0x11, payload, 8);
	c->conf_req_sent = 1;
}

static int ch_ready(struct ch *c)
{
	return c && c->conf_req_sent && c->conf_rsp_got && c->conf_req_got && c->conf_rsp_sent;
}

static void maybe_test_reports(void)
{
	struct ch *ctl = NULL;
	struct ch *intr = NULL;
	int i;
	uint8_t down[10] = { 0xa1, 0x01, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00 };
	uint8_t up[10] = { 0xa1, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
	uint8_t mouse[7] = { 0xa1, 0x02, 0x00, 0x20, 0x00, 0x00, 0x00 };
	for (i = 0; i < CH_MAX; i++) {
		if (!channels[i].used || !channels[i].open) continue;
		if (channels[i].psm == 0x0011) ctl = &channels[i];
		if (channels[i].psm == 0x0013) intr = &channels[i];
	}
	if (!ctl || !intr) return;
	if (!sent_test) {
		sent_test = 1;
		printf("HID channels open\n");
		ox_status("state connected");
		if (!test_bursts) return;
	}
	if (!test_bursts) return;
	if ((report_ticks++ % 5) != 0) return;
	send_acl(intr->remote, down, 10);
	send_acl(intr->remote, up, 10);
	send_acl(intr->remote, mouse, 7);
	reports_sent++;
	printf("test burst %d\n", reports_sent);
	fflush(stdout);
}

static int de_total(const uint8_t *p, int n)
{
	int size_index, hlen, blen;
	if (n < 1) return -1;
	size_index = p[0] & 0x07;
	hlen = 1;
	blen = 0;
	switch (size_index) {
	case 0: blen = 1; break;
	case 1: blen = 2; break;
	case 2: blen = 4; break;
	case 3: blen = 8; break;
	case 4: blen = 16; break;
	case 5:
		if (n < 2) return -1;
		hlen = 2;
		blen = p[1];
		break;
	case 6:
		if (n < 3) return -1;
		hlen = 3;
		blen = (p[1] << 8) | p[2];
		break;
	default:
		return -1;
	}
	if (hlen + blen > n) return -1;
	return hlen + blen;
}

typedef struct { uint8_t *p; int n; int cap; } buf;

static void b_u8(buf *b, uint8_t v) { if (b->n < b->cap) b->p[b->n++] = v; }
static void b_be16(buf *b, uint16_t v) { b_u8(b, (uint8_t)(v >> 8)); b_u8(b, (uint8_t)v); }
static int b_seq(buf *b)
{
	int m = b->n;
	b_u8(b, 0x36);
	b_be16(b, 0);
	return m;
}
static void b_seq_end(buf *b, int m)
{
	int len = b->n - (m + 3);
	b->p[m + 1] = (uint8_t)(len >> 8);
	b->p[m + 2] = (uint8_t)len;
}
static void b_u16el(buf *b, uint16_t v) { b_u8(b, 0x09); b_be16(b, v); }
static void b_uuid16(buf *b, uint16_t v) { b_u8(b, 0x19); b_be16(b, v); }
static void b_uint8(buf *b, uint8_t v) { b_u8(b, 0x08); b_u8(b, v); }
static void b_uint16(buf *b, uint16_t v) { b_u8(b, 0x09); b_be16(b, v); }
static void b_uint32(buf *b, uint32_t v)
{
	b_u8(b, 0x0a);
	b_u8(b, (uint8_t)(v >> 24));
	b_u8(b, (uint8_t)(v >> 16));
	b_u8(b, (uint8_t)(v >> 8));
	b_u8(b, (uint8_t)v);
}
static void b_bool(buf *b, int v) { b_u8(b, 0x28); b_u8(b, v ? 1 : 0); }
static void b_text(buf *b, const uint8_t *s, int n)
{
	b_u8(b, 0x25);
	b_u8(b, (uint8_t)n);
	while (n--) b_u8(b, *s++);
}

static void build_record(void)
{
	uint8_t desc[sizeof(kbd_desc) + sizeof(mouse_desc) + sizeof(cons_desc)];
	buf b;
	int rec, seq, inner, item;
	int n = 0;
	memcpy(desc + n, kbd_desc, sizeof(kbd_desc)); n += (int)sizeof(kbd_desc);
	memcpy(desc + n, mouse_desc, sizeof(mouse_desc)); n += (int)sizeof(mouse_desc);
	memcpy(desc + n, cons_desc, sizeof(cons_desc)); n += (int)sizeof(cons_desc);
	hid_desc = desc;
	hid_desc_len = n;
	b.p = sdp_record;
	b.n = 0;
	b.cap = (int)sizeof(sdp_record);
	rec = b_seq(&b);
	b_u16el(&b, 0x0000); b_uint32(&b, 0x00010001);
	b_u16el(&b, 0x0001);
	seq = b_seq(&b); b_uuid16(&b, 0x1124); b_seq_end(&b, seq);
	b_u16el(&b, 0x0004);
	seq = b_seq(&b);
	inner = b_seq(&b); b_uuid16(&b, 0x0100); b_uint16(&b, 0x0011); b_seq_end(&b, inner);
	inner = b_seq(&b); b_uuid16(&b, 0x0011); b_seq_end(&b, inner);
	b_seq_end(&b, seq);
	b_u16el(&b, 0x0005);
	seq = b_seq(&b); b_uuid16(&b, 0x1002); b_seq_end(&b, seq);
	b_u16el(&b, 0x0006);
	seq = b_seq(&b); b_uint16(&b, 0x656e); b_uint16(&b, 0x006a); b_uint16(&b, 0x0100); b_seq_end(&b, seq);
	b_u16el(&b, 0x0009);
	seq = b_seq(&b);
	inner = b_seq(&b); b_uuid16(&b, 0x1124); b_uint16(&b, 0x0101); b_seq_end(&b, inner);
	b_seq_end(&b, seq);
	b_u16el(&b, 0x000d);
	seq = b_seq(&b);
	inner = b_seq(&b);
	item = b_seq(&b); b_uuid16(&b, 0x0100); b_uint16(&b, 0x0013); b_seq_end(&b, item);
	item = b_seq(&b); b_uuid16(&b, 0x0011); b_seq_end(&b, item);
	b_seq_end(&b, inner);
	b_seq_end(&b, seq);
	b_u16el(&b, 0x0100); b_text(&b, (const uint8_t *)device_name, (int)strlen(device_name));
	b_u16el(&b, 0x0201); b_uint16(&b, 0x0111);
	b_u16el(&b, 0x0202); b_uint8(&b, 0xc0);
	b_u16el(&b, 0x0203); b_uint8(&b, 0x00);
	b_u16el(&b, 0x0204); b_bool(&b, 0);
	b_u16el(&b, 0x0205); b_bool(&b, 1);
	b_u16el(&b, 0x0206);
	seq = b_seq(&b);
	inner = b_seq(&b);
	b_uint8(&b, 0x22);
	b_u8(&b, 0x25);
	b_u8(&b, (uint8_t)n);
	{
		int i;
		for (i = 0; i < n; i++) b_u8(&b, desc[i]);
	}
	b_seq_end(&b, inner);
	b_seq_end(&b, seq);
	b_u16el(&b, 0x0207);
	seq = b_seq(&b);
	inner = b_seq(&b); b_uint16(&b, 0x0409); b_uint16(&b, 0x0100); b_seq_end(&b, inner);
	b_seq_end(&b, seq);
	b_u16el(&b, 0x020a); b_bool(&b, 1);
	b_u16el(&b, 0x020c); b_uint16(&b, 0x0c80);
	b_u16el(&b, 0x020d); b_bool(&b, 1);
	b_u16el(&b, 0x020e); b_bool(&b, 0);
	b_u16el(&b, 0x020f); b_uint16(&b, 0x0640);
	b_u16el(&b, 0x0210); b_uint16(&b, 0x0c80);
	b_seq_end(&b, rec);
	sdp_record_len = b.n;
	printf("sdp record %d bytes, descriptor %d\n", sdp_record_len, n);
	fflush(stdout);
}

static int sdp_match(const uint8_t *p, int n)
{
	static const uint8_t base[12] = { 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0x80, 0x5f, 0x9b, 0x34, 0xfb };
	int off = (p[0] & 0x07) == 5 ? 2 : 3;
	while (off < n) {
		int sz = de_total(p + off, n - off);
		const uint8_t *u = p + off + 1;
		uint32_t uuid;
		if (sz < 0) return 0;
		if (p[off] == 0x19) uuid = (uint32_t)((u[0] << 8) | u[1]);
		else if (p[off] == 0x1a || p[off] == 0x1c) {
			uuid = ((uint32_t)u[0] << 24) | ((uint32_t)u[1] << 16) | ((uint32_t)u[2] << 8) | u[3];
			if (p[off] == 0x1c && memcmp(u + 4, base, 12) != 0) return 0;
		} else return 0;
		if (uuid != 0x1124 && uuid != 0x0100 && uuid != 0x0011 && uuid != 0x0013 && uuid != 0x1002) return 0;
		off += sz;
	}
	return 1;
}

static void sdp_send(struct ch *c, uint8_t pdu, uint16_t tid, const uint8_t *body, int len)
{
	uint8_t pkt[700];
	if (len + 5 > (int)sizeof(pkt)) return;
	pkt[0] = pdu;
	pkt[1] = (uint8_t)(tid >> 8);
	pkt[2] = (uint8_t)tid;
	pkt[3] = (uint8_t)(len >> 8);
	pkt[4] = (uint8_t)len;
	memcpy(pkt + 5, body, (size_t)len);
	send_acl(c->remote, pkt, 5 + len);
}

static void sdp_reply(struct ch *c, uint8_t pdu, uint16_t tid, const uint8_t *data, int size, uint16_t max_count, int offset)
{
	uint8_t body[700];
	int take, room, n;
	if (offset < 0 || offset > size) offset = 0;
	take = size - offset;
	if (max_count && take > (int)max_count) take = (int)max_count;
	room = (int)c->mtu - 16;
	if (room < 32) room = 32;
	if (take > room) take = room;
	if (take > 600) take = 600;
	body[0] = (uint8_t)(take >> 8);
	body[1] = (uint8_t)take;
	memcpy(body + 2, data + offset, (size_t)take);
	n = 2 + take;
	if (offset + take < size) {
		int next = offset + take;
		body[n++] = 2;
		body[n++] = (uint8_t)(next >> 8);
		body[n++] = (uint8_t)next;
	} else body[n++] = 0;
	printf("sdp response %02x off %d take %d/%d max %u mtu %u\n", pdu, offset, take, size, max_count, c->mtu);
	sdp_send(c, pdu, tid, body, n);
}

static void on_sdp(struct ch *c, const uint8_t *p, int n)
{
	uint8_t lists[800];
	buf b;
	uint16_t tid, max_count;
	int off = 5, sz, outer, offset = 0, match = 1;
	if (n < 5) return;
	log_hex("sdp", p, n);
	tid = (uint16_t)((p[1] << 8) | p[2]);
	if (p[0] == 0x04) {
		static const uint8_t handle[4] = { 0x00, 0x01, 0x00, 0x01 };
		static const uint8_t invalid[2] = { 0x00, 0x02 };
		if (n < 9) return;
		if (memcmp(p + off, handle, 4) != 0) {
			sdp_send(c, 0x01, tid, invalid, 2);
			return;
		}
		off += 4;
	} else if (p[0] == 0x02 || p[0] == 0x06) {
		sz = de_total(p + off, n - off);
		if (sz < 0) return;
		match = sdp_match(p + off, sz);
		off += sz;
	} else return;
	if (off + 2 > n) return;
	max_count = (uint16_t)((p[off] << 8) | p[off + 1]);
	off += 2;
	if (p[0] == 0x02) {
		uint8_t found[9] = { 0x00, 0x01, 0x00, 0x01, 0x00, 0x01, 0x00, 0x01, 0x00 };
		uint8_t empty[5] = { 0, 0, 0, 0, 0 };
		printf("sdp search match %d\n", match);
		sdp_send(c, 0x03, tid, match ? found : empty, match ? 9 : 5);
		return;
	}
	sz = de_total(p + off, n - off);
	if (sz < 0) return;
	off += sz;
	if (off + 3 <= n && p[off] == 2) offset = (p[off + 1] << 8) | p[off + 2];
	if (p[0] == 0x04) {
		sdp_reply(c, 0x05, tid, sdp_record, sdp_record_len, max_count, offset);
		return;
	}
	b.p = lists;
	b.n = 0;
	b.cap = (int)sizeof(lists);
	outer = b_seq(&b);
	if (match && sdp_record_len + b.n < b.cap) {
		memcpy(b.p + b.n, sdp_record, (size_t)sdp_record_len);
		b.n += sdp_record_len;
	}
	b_seq_end(&b, outer);
	sdp_reply(c, 0x07, tid, lists, b.n, max_count, offset);
}

static void on_hid(struct ch *c, const uint8_t *p, int n)
{
	uint8_t rsp[2];
	if (n < 1) return;
	printf("hid psm %04x hdr %02x\n", c->psm, p[0]);
	log_hex("hid", p, n);
	if (c->psm != 0x0011) return;
	rsp[0] = 0x00;
	if ((p[0] & 0xf0) == 0x60) {
		rsp[0] = 0xa0;
		rsp[1] = 0x01;
		send_acl(c->remote, rsp, 2);
		return;
	}
	send_acl(c->remote, rsp, 1);
}

static void on_l2cap(const uint8_t *p, int n)
{
	uint16_t cid, len;
	uint8_t code, ident;
	uint16_t plen, psm, scid, dcid, flags, result, info;
	struct ch *c;
	uint8_t payload[16];
	if (n < 4) return;
	len = (uint16_t)(p[0] | (p[1] << 8));
	cid = (uint16_t)(p[2] | (p[3] << 8));
	if (4 + len > n) return;
	p += 4;
	n = len;
	if (cid != 0x0001) {
		c = ch_by_local(cid);
		if (!c) return;
		if (c->psm == 0x0001) on_sdp(c, p, n);
		else on_hid(c, p, n);
		return;
	}
	if (n < 4) return;
	code = p[0];
	ident = p[1];
	plen = (uint16_t)(p[2] | (p[3] << 8));
	printf("l2cap code %02x ident %02x\n", code, ident);
	if (code == 0x02 && plen >= 4) {
		psm = (uint16_t)(p[4] | (p[5] << 8));
		scid = (uint16_t)(p[6] | (p[7] << 8));
		printf("l2cap connect psm %04x scid %04x\n", psm, scid);
		if (psm != 0x0001 && psm != 0x0011 && psm != 0x0013) {
			payload[0] = 0; payload[1] = 0;
			payload[2] = (uint8_t)scid; payload[3] = (uint8_t)(scid >> 8);
			payload[4] = 0x02; payload[5] = 0x00;
			payload[6] = 0; payload[7] = 0;
			sig_send(0x03, ident, payload, 8);
			return;
		}
		c = ch_alloc(psm, scid);
		if (!c) return;
		payload[0] = (uint8_t)c->local; payload[1] = (uint8_t)(c->local >> 8);
		payload[2] = (uint8_t)scid; payload[3] = (uint8_t)(scid >> 8);
		payload[4] = 0; payload[5] = 0; payload[6] = 0; payload[7] = 0;
		sig_send(0x03, ident, payload, 8);
		send_config_req(c);
		return;
	}
	if (code == 0x04 && plen >= 4) {
		dcid = (uint16_t)(p[4] | (p[5] << 8));
		flags = (uint16_t)(p[6] | (p[7] << 8));
		c = ch_by_local(dcid);
		printf("l2cap config req dcid %04x\n", dcid);
		if (c) {
			int o = 8;
			c->conf_req_got = 1;
			while (o + 2 <= 4 + plen) {
				uint8_t t = p[o];
				uint8_t l = p[o + 1];
				if (t == 0x01 && l == 2 && o + 4 <= 4 + plen) {
					c->mtu = (uint16_t)(p[o + 2] | (p[o + 3] << 8));
					printf("peer mtu %u\n", c->mtu);
				}
				o += 2 + l;
			}
			payload[0] = (uint8_t)c->remote; payload[1] = (uint8_t)(c->remote >> 8);
			payload[2] = (uint8_t)flags; payload[3] = (uint8_t)(flags >> 8);
			payload[4] = 0; payload[5] = 0;
			sig_send(0x05, ident, payload, 6);
			c->conf_rsp_sent = 1;
			if (ch_ready(c)) {
				c->open = 1;
				printf("channel psm %04x open\n", c->psm);
				maybe_test_reports();
			}
		}
		return;
	}
	if (code == 0x05 && plen >= 6) {
		scid = (uint16_t)(p[4] | (p[5] << 8));
		result = (uint16_t)(p[8] | (p[9] << 8));
		c = ch_by_local(scid);
		printf("l2cap config rsp scid %04x result %u\n", scid, result);
		if (c && result == 0) {
			c->conf_rsp_got = 1;
			if (ch_ready(c)) {
				c->open = 1;
				printf("channel psm %04x open\n", c->psm);
				maybe_test_reports();
			}
		}
		return;
	}
	if (code == 0x06 && plen >= 4) {
		dcid = (uint16_t)(p[4] | (p[5] << 8));
		scid = (uint16_t)(p[6] | (p[7] << 8));
		payload[0] = (uint8_t)dcid; payload[1] = (uint8_t)(dcid >> 8);
		payload[2] = (uint8_t)scid; payload[3] = (uint8_t)(scid >> 8);
		sig_send(0x07, ident, payload, 4);
		c = ch_by_local(dcid);
		if (c) c->used = 0;
		return;
	}
	if (code == 0x0a && plen >= 2) {
		info = (uint16_t)(p[4] | (p[5] << 8));
		printf("l2cap info %04x\n", info);
		payload[0] = (uint8_t)info; payload[1] = (uint8_t)(info >> 8);
		if (info == 0x0002) {
			payload[2] = 0; payload[3] = 0;
			payload[4] = 0; payload[5] = 0; payload[6] = 0; payload[7] = 0;
			sig_send(0x0b, ident, payload, 8);
		} else if (info == 0x0001) {
			payload[2] = 0; payload[3] = 0;
			payload[4] = 0x30; payload[5] = 0x00;
			sig_send(0x0b, ident, payload, 6);
		} else {
			payload[2] = 0x01; payload[3] = 0x00;
			sig_send(0x0b, ident, payload, 4);
		}
	}
}

static void on_acl(const uint8_t *p, int n)
{
	uint16_t handle, dlen, pb;
	if (n < 4) return;
	handle = (uint16_t)(p[0] | (p[1] << 8));
	dlen = (uint16_t)(p[2] | (p[3] << 8));
	pb = (uint16_t)((handle >> 12) & 0x3);
	handle &= 0x0fff;
	if (handle != con_handle || 4 + dlen > n) return;
	p += 4;
	if (pb == 0x2 || pb == 0x0) {
		acl_asm_len = 0;
		acl_asm_need = 0;
	}
	if (acl_asm_len + dlen > (int)sizeof(acl_asm)) return;
	memcpy(acl_asm + acl_asm_len, p, dlen);
	acl_asm_len += dlen;
	if (acl_asm_len >= 4) {
		acl_asm_need = 4 + (acl_asm[0] | (acl_asm[1] << 8));
		if (acl_asm_len >= acl_asm_need) on_l2cap(acl_asm, acl_asm_need);
	}
}

static void reset_link(void)
{
	connected = 0;
	encrypted = 0;
	sent_test = 0;
	acl_in_flight = 0;
	acl_asm_len = 0;
	acl_asm_need = 0;
	mouse_x = mouse_y = mouse_wheel = mouse_pan = 0;
	mouse_buttons = 0;
	memset(channels, 0, sizeof(channels));
}

static void on_event(const uint8_t *p, int n)
{
	uint8_t code;
	uint16_t opcode;
	uint8_t param[32];
	if (n < 2) return;
	code = p[0];
	if (code == 0x13 && n >= 3) {
		int i;
		for (i = 0; i < p[2] && 3 + i * 4 + 4 <= n; i++) acl_in_flight -= p[5 + i * 4] | (p[6 + i * 4] << 8);
		if (acl_in_flight < 0) acl_in_flight = 0;
		return;
	}
	printf("evt %02x len %u\n", code, p[1]);
	if (code == 0x0e && n >= 6) {
		opcode = (uint16_t)(p[3] | (p[4] << 8));
		cmd_done = opcode;
		cmd_status = p[5];
		printf("complete %04x status %02x\n", opcode, p[5]);
		if (opcode == 0x1005 && n >= 12 && p[5] == 0) {
			acl_mtu = (uint16_t)(p[6] | (p[7] << 8));
			if (acl_mtu < 20 || acl_mtu > 1021) acl_mtu = 27;
			printf("acl mtu %u\n", acl_mtu);
		}
		return;
	}
	if (code == 0x0f && n >= 6) {
		opcode = (uint16_t)(p[4] | (p[5] << 8));
		cmd_done = opcode;
		cmd_status = p[2];
		printf("status %04x %02x\n", opcode, p[2]);
		return;
	}
	if (code == 0x04 && n >= 10) {
		memcpy(peer, p + 2, 6);
		have_peer = 1;
		printf("connection request\n");
		ox_status("state pairing");
		memcpy(param, peer, 6);
		param[6] = 0x01;
		hci_cmd(0x0409, param, 7);
		return;
	}
	if (code == 0x03 && n >= 13) {
		printf("connection complete status %02x handle %04x\n", p[2], (unsigned)(p[3] | (p[4] << 8)));
		if (p[2] == 0) {
			connected = 1;
			encrypted = n >= 14 ? p[12] : 0;
			con_handle = (uint16_t)(p[3] | (p[4] << 8));
			memcpy(peer, p + 5, 6);
			have_peer = 1;
		}
		return;
	}
	if (code == 0x05) {
		printf("disconnected\n");
		reset_link();
		ox_status("state waiting");
		return;
	}
	if (code == 0x08 && n >= 5) {
		encrypted = p[5];
		printf("encryption change %u\n", encrypted);
		return;
	}
	if (code == 0x17 && n >= 8) {
		printf("link key request\n");
		memcpy(param, p + 2, 6);
		if (find_key(p + 2)) {
			memcpy(param + 6, link_key, 16);
			hci_cmd(0x040b, param, 22);
		} else {
			hci_cmd(0x040c, param, 6);
		}
		return;
	}
	if (code == 0x18 && n >= 25) {
		memcpy(peer, p + 2, 6);
		memcpy(link_key, p + 8, 16);
		link_key_type = p[24];
		have_peer = 1;
		save_key(p + 2);
		printf("link key type %u saved\n", link_key_type);
		return;
	}
	if (code == 0x16 && n >= 8) {
		memcpy(param, p + 2, 6);
		hci_cmd(0x040e, param, 6);
		return;
	}
	if (code == 0x31 && n >= 8) {
		printf("io capability request\n");
		memcpy(param, p + 2, 6);
		param[6] = 0x03;
		param[7] = 0x00;
		param[8] = 0x04;
		hci_cmd(0x042b, param, 9);
		return;
	}
	if (code == 0x33 && n >= 8) {
		printf("user confirmation\n");
		memcpy(param, p + 2, 6);
		hci_cmd(0x042c, param, 6);
		return;
	}
	if (code == 0x36 && n >= 9) {
		printf("pairing complete status %02x\n", p[8]);
		if (p[8] == 0 && connected && !encrypted) {
			param[0] = (uint8_t)con_handle;
			param[1] = (uint8_t)(con_handle >> 8);
			param[2] = 0x01;
			hci_cmd(0x0413, param, 3);
		}
	}
}

static void handle_h4(const uint8_t *p, int n)
{
	if (n < 1) return;
	if (p[0] == 0x04 && n >= 3 && n >= 3 + p[2]) on_event(p + 1, n - 1);
	else if (p[0] == 0x02 && n >= 5) on_acl(p + 1, n - 1);
}

static int pull_h4(void)
{
	int need;
	if (rxlen < 1) return 0;
	if (rxbuf[0] == 0x04) {
		if (rxlen < 3) return 0;
		need = 3 + rxbuf[2];
	} else if (rxbuf[0] == 0x02) {
		if (rxlen < 5) return 0;
		need = 5 + (rxbuf[3] | (rxbuf[4] << 8));
	} else {
		memmove(rxbuf, rxbuf + 1, (size_t)(--rxlen));
		return 1;
	}
	if (need > (int)sizeof(rxbuf)) {
		rxlen = 0;
		return 0;
	}
	if (rxlen < need) return 0;
	handle_h4(rxbuf, need);
	memmove(rxbuf, rxbuf + need, (size_t)(rxlen - need));
	rxlen -= need;
	return 1;
}

static int pump(int timeout_ms, int extra_fd)
{
	fd_set fds;
	struct timeval tv;
	uint8_t tmp[512];
	int n;
	FD_ZERO(&fds);
	FD_SET(hci_fd, &fds);
	if (extra_fd >= 0) FD_SET(extra_fd, &fds);
	tv.tv_sec = timeout_ms / 1000;
	tv.tv_usec = (timeout_ms % 1000) * 1000;
	if (select((extra_fd > hci_fd ? extra_fd : hci_fd) + 1, &fds, NULL, NULL, &tv) <= 0) return 0;
	if (!FD_ISSET(hci_fd, &fds)) return 0;
	n = (int)read(hci_fd, tmp, sizeof(tmp));
	if (n <= 0) return -1;
	if (rxlen + n > (int)sizeof(rxbuf)) rxlen = 0;
	memcpy(rxbuf + rxlen, tmp, (size_t)n);
	rxlen += n;
	while (pull_h4()) {}
	return 1;
}

static int wait_cmd(uint16_t opcode, int ms)
{
	int left = ms;
	cmd_done = 0;
	cmd_status = -1;
	while (left > 0) {
		if (cmd_done == opcode) return cmd_status;
		if (pump(50, -1) < 0) return -1;
		left -= 50;
	}
	printf("timeout %04x\n", opcode);
	return -1;
}

static void ox_status(const char *line)
{
	printf("%s\n", line);
	fflush(stdout);
	if (client_fd >= 0) {
		char buf[160];
		int n = snprintf(buf, sizeof(buf), "%s\n", line);
		if (n > 0 && write(client_fd, buf, (size_t)n) < 0) session_stop = 1;
	}
}

static void release_inputs(void)
{
	struct ch *intr = NULL;
	int i;
	uint8_t zero_key[10] = { 0xa1, 0x01, 0, 0, 0, 0, 0, 0, 0, 0 };
	uint8_t zero_mouse[7] = { 0xa1, 0x02, 0, 0, 0, 0, 0 };
	for (i = 0; i < CH_MAX; i++) {
		if (channels[i].used && channels[i].open && channels[i].psm == 0x0013) intr = &channels[i];
	}
	if (!intr) return;
	send_acl(intr->remote, zero_key, 10);
	send_acl(intr->remote, zero_mouse, 7);
}

static int take_axis(int *value)
{
	int n = *value;
	if (n > 127) n = 127;
	if (n < -127) n = -127;
	*value -= n;
	return n;
}

static int mouse_pending(void)
{
	return mouse_x || mouse_y || mouse_wheel || mouse_pan;
}

static void send_mouse(void)
{
	struct ch *intr = NULL;
	uint8_t rpt[7] = { 0xa1, 0x02, 0, 0, 0, 0, 0 };
	int i;
	for (i = 0; i < CH_MAX; i++) {
		if (channels[i].used && channels[i].open && channels[i].psm == 0x0013) intr = &channels[i];
	}
	if (!intr) {
		mouse_x = mouse_y = mouse_wheel = mouse_pan = 0;
		return;
	}
	rpt[2] = mouse_buttons;
	rpt[3] = (uint8_t)take_axis(&mouse_x);
	rpt[4] = (uint8_t)take_axis(&mouse_y);
	rpt[5] = (uint8_t)take_axis(&mouse_wheel);
	rpt[6] = (uint8_t)take_axis(&mouse_pan);
	send_acl(intr->remote, rpt, 7);
}

static void flush_mouse(void)
{
	if (mouse_pending() && acl_in_flight < 2) send_mouse();
}

static void handle_client_line(char *line)
{
	int code, down, dx, dy;
	if (strncmp(line, "name ", 5) == 0 && line[5]) {
		snprintf(device_name, sizeof(device_name), "%s", line + 5);
	} else if (strncmp(line, "key ", 4) == 0 && sscanf(line + 4, "%d %d", &code, &down) == 2) {
		uint8_t rpt[10] = { 0xa1, 0x01, 0, 0, 0, 0, 0, 0, 0, 0 };
		struct ch *intr = NULL;
		int i;
		if (down) rpt[4] = (uint8_t)code;
		for (i = 0; i < CH_MAX; i++) {
			if (channels[i].used && channels[i].open && channels[i].psm == 0x0013) intr = &channels[i];
		}
		if (intr) send_acl(intr->remote, rpt, 10);
	} else if (strncmp(line, "mouse ", 6) == 0 && sscanf(line + 6, "%d %d", &dx, &dy) == 2) {
		uint8_t rpt[7] = { 0xa1, 0x02, 0, 0, 0, 0, 0 };
		struct ch *intr = NULL;
		int i;
		rpt[3] = (uint8_t)dx;
		rpt[4] = (uint8_t)dy;
		for (i = 0; i < CH_MAX; i++) {
			if (channels[i].used && channels[i].open && channels[i].psm == 0x0013) intr = &channels[i];
		}
		if (intr) send_acl(intr->remote, rpt, 7);
	} else if (strncmp(line, "kbd ", 4) == 0) {
		int mod, k0, k1, k2, k3, k4, k5;
		struct ch *intr = NULL;
		int i;
		uint8_t rpt[10];
		if (sscanf(line + 4, "%d %d %d %d %d %d %d", &mod, &k0, &k1, &k2, &k3, &k4, &k5) != 7) return;
		if (mouse_pending()) send_mouse();
		rpt[0] = 0xa1; rpt[1] = 0x01; rpt[2] = (uint8_t)mod; rpt[3] = 0;
		rpt[4] = (uint8_t)k0; rpt[5] = (uint8_t)k1; rpt[6] = (uint8_t)k2;
		rpt[7] = (uint8_t)k3; rpt[8] = (uint8_t)k4; rpt[9] = (uint8_t)k5;
		for (i = 0; i < CH_MAX; i++) {
			if (channels[i].used && channels[i].open && channels[i].psm == 0x0013) intr = &channels[i];
		}
		if (intr) send_acl(intr->remote, rpt, 10);
	} else if (strncmp(line, "pad ", 4) == 0) {
		int buttons, dx, dy, wheel, pan, changed;
		if (sscanf(line + 4, "%d %d %d %d %d", &buttons, &dx, &dy, &wheel, &pan) != 5) return;
		changed = (uint8_t)buttons != mouse_buttons;
		if (changed && mouse_pending()) send_mouse();
		mouse_buttons = (uint8_t)buttons;
		mouse_x += dx;
		mouse_y += dy;
		mouse_wheel += wheel;
		mouse_pan += pan;
		if (changed) send_mouse();
	} else if (strncmp(line, "cons ", 5) == 0) {
		int usage;
		struct ch *intr = NULL;
		int i;
		uint8_t rpt[4] = { 0xa1, 0x03, 0, 0 };
		if (sscanf(line + 5, "%d", &usage) != 1) return;
		rpt[2] = (uint8_t)usage;
		rpt[3] = (uint8_t)(usage >> 8);
		for (i = 0; i < CH_MAX; i++) {
			if (channels[i].used && channels[i].open && channels[i].psm == 0x0013) intr = &channels[i];
		}
		if (intr) send_acl(intr->remote, rpt, 4);
	} else if (strcmp(line, "sleep") == 0) {
		uint8_t rpt[3] = { 0xa1, 0x04, 0x01 };
		int i;
		for (i = 0; i < CH_MAX; i++) {
			if (!channels[i].used || !channels[i].open || channels[i].psm != 0x0013) continue;
			send_acl(channels[i].remote, rpt, 3);
			rpt[2] = 0;
			send_acl(channels[i].remote, rpt, 3);
		}
	} else if (strcmp(line, "stop") == 0) {
		if (connected) {
			uint8_t param[3] = { (uint8_t)con_handle, (uint8_t)(con_handle >> 8), 0x13 };
			release_inputs();
			hci_cmd(0x0406, param, 3);
		}
	}
}

static int read_client(void)
{
	char tmp[256];
	char line[128];
	int n, i;
	if (client_fd < 0) return 0;
	n = (int)read(client_fd, tmp, sizeof(tmp));
	if (n == 0) return -1;
	if (n < 0) {
		if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) return 0;
		return -1;
	}
	for (i = 0; i < n; i++) {
		if (tmp[i] == '\n' || client_acc_n >= (int)sizeof(client_acc) - 1) {
			int len = client_acc_n;
			if (len > (int)sizeof(line) - 1) len = (int)sizeof(line) - 1;
			memcpy(line, client_acc, (size_t)len);
			line[len] = 0;
			client_acc_n = 0;
			if (line[0]) handle_client_line(line);
		} else {
			client_acc[client_acc_n++] = tmp[i];
		}
	}
	return 0;
}

void ox_set_name(const char *name)
{
	if (!name || !name[0]) return;
	snprintf(device_name, sizeof(device_name), "%s", name);
}

static void drop_link(void)
{
	uint8_t off = 0;
	uint8_t param[3];
	int i;
	if (hci_fd < 0) return;
	hci_cmd(0x0c1a, &off, 1);
	wait_cmd(0x0c1a, 500);
	if (connected) {
		param[0] = (uint8_t)con_handle;
		param[1] = (uint8_t)(con_handle >> 8);
		param[2] = 0x13;
		hci_cmd(0x0406, param, 3);
		for (i = 0; i < 40 && connected; i++) if (pump(50, -1) < 0) break;
	}
	hci_cmd(0x0c03, NULL, 0);
	wait_cmd(0x0c03, 1000);
}

int ox_session(int client, int bursts)
{
	uint8_t name[248];
	uint8_t mask[8] = { 0xff, 0xff, 0xfb, 0xff, 0x07, 0xf8, 0xbf, 0x3d };
	uint8_t cod[3] = { 0xc0, 0x25, 0x00 };
	uint8_t one = 1;
	uint8_t scan = 3;
	uint8_t policy[2] = { 0x01, 0x00 };
	void (*old_term)(int);
	void (*old_int)(int);
	client_fd = client;
	test_bursts = bursts;
	session_stop = 0;
	restored = 0;
	if (client < 0) {
		FILE *f = fopen("/var/root/com.fuckyouryan.onyx.rollback.plist", "w");
		if (f) {
			fputs("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
				"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
				"<plist version=\"1.0\"><dict>\n"
				"<key>Label</key><string>com.fuckyouryan.onyx.rollback</string>\n"
				"<key>ProgramArguments</key><array>\n"
				"<string>/bin/sh</string><string>/var/root/onyx-rollback.sh</string><string>120</string>\n"
				"</array>\n"
				"<key>RunAtLoad</key><true/>\n"
				"</dict></plist>\n", f);
			fclose(f);
			run("launchctl unload /var/root/com.fuckyouryan.onyx.rollback.plist >/dev/null 2>&1");
			run("launchctl load /var/root/com.fuckyouryan.onyx.rollback.plist");
		}
	}
	restored = 0;
	memset(unloaded, 0, sizeof(unloaded));
	reset_link();
	hci_fd = -1;
	wake_fd = -1;
	rxlen = 0;
	client_acc_n = 0;
	reports_sent = 0;
	report_ticks = 0;
	if (client_fd >= 0) {
		int flags = fcntl(client_fd, F_GETFL, 0);
		if (flags >= 0) fcntl(client_fd, F_SETFL, flags | O_NONBLOCK);
	}
	setvbuf(stdout, NULL, _IOLBF, 0);
	signal(SIGPIPE, SIG_IGN);
	signal(SIGALRM, on_signal);
	old_term = signal(SIGTERM, on_signal);
	old_int = signal(SIGINT, on_signal);
	signal(SIGSEGV, on_crash);
	signal(SIGBUS, on_crash);
	signal(SIGABRT, on_crash);
	alarm(client >= 0 ? 0 : 100);
	ox_status("state starting");
	printf("onyx-hid start\n");
	read_registry();
	build_record();
	stop_stack();
	run("/usr/sbin/BlueTool -F boot");
	run("/usr/sbin/BlueTool -F init");
	bluetool_script();
	wake_fd = open("/dev/btwake", O_RDWR);
	if (wake_fd >= 0) usleep(10000);
	hci_fd = open_uart();
	printf("uart fd %d\n", hci_fd);
	if (hci_fd < 0) {
		ox_status("state error uart");
		restore_jobs();
		return 1;
	}
	hci_cmd(0x0c03, NULL, 0);
	wait_cmd(0x0c03, 1500);
	usleep(200000);
	hci_cmd(0x1005, NULL, 0);
	wait_cmd(0x1005, 1000);
	hci_cmd(0x0c01, mask, 8);
	wait_cmd(0x0c01, 1000);
	hci_cmd(0x0c56, &one, 1);
	wait_cmd(0x0c56, 1000);
	hci_cmd(0x0c24, cod, 3);
	wait_cmd(0x0c24, 1000);
	memset(name, 0, sizeof(name));
	snprintf((char *)name, sizeof(name), "%s", device_name);
	hci_cmd(0x0c13, name, 248);
	wait_cmd(0x0c13, 1000);
	hci_cmd(0x080f, policy, 2);
	wait_cmd(0x080f, 1000);
	hci_cmd(0x0c1a, &scan, 1);
	wait_cmd(0x0c1a, 1000);
	ox_status("state waiting");
	printf("READY %s %02x:%02x:%02x:%02x:%02x:%02x\n", device_name, mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
	fflush(stdout);
	while (!session_stop) {
		if (read_client() < 0) break;
		flush_mouse();
		if (pump(100, client_fd) < 0) break;
		flush_mouse();
		if (test_bursts && sent_test) maybe_test_reports();
		if (test_bursts && reports_sent >= 12) break;
	}
	release_inputs();
	drop_link();
	ox_status("state idle");
	printf("onyx-hid stopping reports=%d\n", reports_sent);
	restore_jobs();
	run("launchctl unload /var/root/com.fuckyouryan.onyx.rollback.plist >/dev/null 2>&1");
	signal(SIGTERM, old_term);
	signal(SIGINT, old_int);
	printf("onyx-hid done\n");
	return reports_sent ? 0 : 2;
}

#ifndef OXY_LIB
int main(void)
{
	return ox_session(-1, 1);
}
#endif
