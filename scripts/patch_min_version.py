#!/usr/bin/env python3
import struct
import sys

LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
PLATFORM_IOS = 2

FAT_MAGIC = 0xCAFEBABE
MH_MAGIC = 0xFEEDFACE
MH_MAGIC_64 = 0xFEEDFACF

CPU_TYPE_ARM = 12
CPU_TYPE_ARM64 = 0x100000C
ARCH_NAMES = {CPU_TYPE_ARM: "armv7", CPU_TYPE_ARM64: "arm64"}


def pack_version(major, minor, patch=0):
	return (major << 16) | (minor << 8) | patch


def patch_macho(buf, offset, min_ver, sdk_ver):
	magic = struct.unpack_from("<I", buf, offset)[0]
	if magic == MH_MAGIC:
		ncmds = struct.unpack_from("<I", buf, offset + 16)[0]
		lc = offset + 28
	elif magic == MH_MAGIC_64:
		ncmds = struct.unpack_from("<I", buf, offset + 16)[0]
		lc = offset + 32
	else:
		raise ValueError("not a Mach-O at %#x" % offset)
	patched = False
	for _ in range(ncmds):
		cmd, cmdsize = struct.unpack_from("<II", buf, lc)
		if cmd == LC_VERSION_MIN_IPHONEOS:
			# version at +8, sdk at +12. UIKit reads sdk as the linked-on
			# version. Below 8.0 it aborts layout guides ("compatibility flow").
			struct.pack_into("<I", buf, lc + 8, min_ver)
			if sdk_ver:
				struct.pack_into("<I", buf, lc + 12, sdk_ver)
			patched = True
		elif cmd == LC_BUILD_VERSION:
			platform = struct.unpack_from("<I", buf, lc + 8)[0]
			if platform == PLATFORM_IOS:
				struct.pack_into("<I", buf, lc + 12, min_ver)
				if sdk_ver:
					struct.pack_into("<I", buf, lc + 16, sdk_ver)
				patched = True
		lc += cmdsize
	if not patched:
		raise ValueError("no iOS min-version load command found")


def main(path, version, if_present=False, per_arch=None, sdk_version=None):
	default_min_ver = pack_version(*[int(p) for p in version.split(".")])
	sdk_ver = pack_version(*[int(p) for p in sdk_version.split(".")]) if sdk_version else 0
	arch_vers = {}
	for arch, ver in (per_arch or {}).items():
		arch_vers[arch] = pack_version(*[int(p) for p in ver.split(".")])
	with open(path, "r+b") as f:
		buf = bytearray(f.read())
		try:
			magic_be = struct.unpack_from(">I", buf, 0)[0]
			if magic_be == FAT_MAGIC:
				nfat = struct.unpack_from(">I", buf, 4)[0]
				for i in range(nfat):
					arch_off = 8 + i * 20
					cputype = struct.unpack_from(">I", buf, arch_off)[0]
					offset = struct.unpack_from(">I", buf, arch_off + 8)[0]
					arch = ARCH_NAMES.get(cputype, "%#x" % cputype)
					min_ver = arch_vers.get(arch, default_min_ver)
					patch_macho(buf, offset, min_ver, sdk_ver)
					print("  slice %s: min iOS -> %s sdk -> %s" % (arch, min_ver, sdk_ver or "unchanged"))
			else:
				patch_macho(buf, 0, default_min_ver, sdk_ver)
		except ValueError:
			if not if_present:
				raise
			print("no min-version command in %s, left as-is" % path)
			return
		f.seek(0)
		f.write(buf)
	print("patched %s: min iOS -> %s" % (path, version))


if __name__ == "__main__":
	if len(sys.argv) < 3:
		sys.exit("usage: patch_min_version.py <binary> <version> [--if-present] [--sdk 14.0] [armv7=6.0 arm64=7.0 ...]")
	per_arch = {}
	sdk_version = None
	args = sys.argv[3:]
	while args:
		arg = args.pop(0)
		if arg == "--sdk":
			sdk_version = args.pop(0)
		elif arg.startswith("--sdk="):
			sdk_version = arg.split("=", 1)[1]
		elif "=" in arg and not arg.startswith("--"):
			arch, ver = arg.split("=", 1)
			per_arch[arch] = ver
	main(sys.argv[1], sys.argv[2], "--if-present" in sys.argv[3:], per_arch or None, sdk_version)
