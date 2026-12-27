#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach.h>
#include <stdio.h>
#include <string.h>

typedef mach_port_t io_object_t;
typedef io_object_t io_registry_entry_t;
typedef io_object_t io_iterator_t;
typedef char io_name_t[128];
typedef char io_string_t[512];

#define kIORegistryIterateRecursively 1

kern_return_t IOMasterPort(mach_port_t bootstrapPort, mach_port_t *masterPort);
io_registry_entry_t IORegistryGetRootEntry(mach_port_t masterPort);
kern_return_t IORegistryEntryGetChildIterator(io_registry_entry_t entry, const io_name_t plane, io_iterator_t *iterator);
kern_return_t IORegistryEntryGetName(io_registry_entry_t entry, io_name_t name);
kern_return_t IORegistryEntryGetPath(io_registry_entry_t entry, const io_name_t plane, io_string_t path);
kern_return_t IORegistryEntryCreateCFProperties(io_registry_entry_t entry, CFMutableDictionaryRef *properties, CFAllocatorRef allocator, uint32_t options);
io_object_t IOIteratorNext(io_iterator_t iterator);
kern_return_t IOObjectRelease(io_object_t object);

static int interesting(const char *name)
{
	char buf[128];
	size_t i;
	for (i = 0; name[i] && i + 1 < sizeof(buf); i++) {
		char c = name[i];
		if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
		buf[i] = c;
	}
	buf[i] = 0;
	return strstr(buf, "bluetooth") || strstr(buf, "uart");
}

static void dump_props(io_registry_entry_t entry, const char *plane)
{
	io_name_t name;
	io_string_t path;
	CFMutableDictionaryRef props = NULL;
	name[0] = 0;
	path[0] = 0;
	IORegistryEntryGetName(entry, name);
	IORegistryEntryGetPath(entry, plane, path);
	printf("ENTRY name=%s plane=%s path=%s\n", name, plane, path);
	if (IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) != 0 || !props) {
		printf("  no properties\n");
		return;
	}
	CFDataRef xml = CFPropertyListCreateData(kCFAllocatorDefault, props, kCFPropertyListXMLFormat_v1_0, 0, NULL);
	if (xml) {
		fwrite(CFDataGetBytePtr(xml), 1, (size_t)CFDataGetLength(xml), stdout);
		fputc('\n', stdout);
		CFRelease(xml);
	} else {
		CFShow(props);
	}
	CFRelease(props);
}

static void walk(io_registry_entry_t entry, const char *plane, int depth)
{
	io_iterator_t children = 0;
	io_object_t child;
	if (depth > 16) return;
	if (IORegistryEntryGetChildIterator(entry, plane, &children) != 0) return;
	while ((child = IOIteratorNext(children))) {
		io_name_t name;
		name[0] = 0;
		IORegistryEntryGetName(child, name);
		if (interesting(name)) dump_props(child, plane);
		walk(child, plane, depth + 1);
		IOObjectRelease(child);
	}
	IOObjectRelease(children);
}

int main(void)
{
	mach_port_t master = MACH_PORT_NULL;
	io_registry_entry_t root;
	if (IOMasterPort(MACH_PORT_NULL, &master) != 0) {
		fprintf(stderr, "IOMasterPort failed\n");
		return 1;
	}
	root = IORegistryGetRootEntry(master);
	if (!root) {
		fprintf(stderr, "no registry root\n");
		return 1;
	}
	walk(root, "IODeviceTree", 0);
	walk(root, "IOService", 0);
	IOObjectRelease(root);
	return 0;
}
