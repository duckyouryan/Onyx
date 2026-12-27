#!/usr/bin/env python3
import re
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SVG = ROOT / "onyx.svg"
OUT = ROOT / "Resources"
BG = (0x15, 0x15, 0x15)


def chunk(tag, data):
	return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rgba):
	raw = bytearray()
	stride = width * 4
	for y in range(height):
		raw.append(0)
		raw.extend(rgba[y * stride:(y + 1) * stride])
	png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
	png += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
	path.write_bytes(png)


def solid(width, height, rgb):
	pix = bytes(rgb) + b"\xff"
	return pix * (width * height)


def parse_color(text):
	text = text.lstrip("#")
	return tuple(int(text[i:i + 2], 16) for i in (0, 2, 4))


def points(text):
	nums = [float(v) for v in re.split(r"[,\s]+", text.strip()) if v]
	return list(zip(nums[0::2], nums[1::2]))


def inside(x, y, poly):
	hit = False
	j = len(poly) - 1
	for i, (xi, yi) in enumerate(poly):
		xj, yj = poly[j]
		if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi):
			hit = not hit
		j = i
	return hit


def in_round_rect(x, y, size, radius):
	if x < 0 or y < 0 or x >= size or y >= size:
		return False
	cx = x
	cy = y
	if x < radius:
		cx = radius
	elif x > size - radius:
		cx = size - radius
	if y < radius:
		cy = radius
	elif y > size - radius:
		cy = size - radius
	dx = x - cx
	dy = y - cy
	return dx * dx + dy * dy <= radius * radius


def blend(dst, src, opacity):
	if opacity >= 1:
		return src
	keep = 1 - opacity
	return tuple(int(dst[i] * keep + src[i] * opacity) for i in range(3))


def render_icon(size):
	text = SVG.read_text()
	polys = []
	for match in re.finditer(
		r'<polygon points="([^"]+)" fill="(#[0-9A-Fa-f]{6})"(?: fill-opacity="([0-9.]+)")?',
		text,
	):
		opacity = float(match.group(3)) if match.group(3) else 1.0
		polys.append((points(match.group(1)), parse_color(match.group(2)), opacity))
	c0 = (0x1D, 0x1F, 0x26)
	c1 = (0x0C, 0x0D, 0x11)
	buf = bytearray(size * size * 4)
	scale = 128.0 / size
	for y in range(size):
		sy = (y + 0.5) * scale
		row = y * size * 4
		for x in range(size):
			sx = (x + 0.5) * scale
			if not in_round_rect(sx, sy, 128.0, 28.0):
				continue
			t = (sx + sy) / 256.0
			rgb = tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3))
			for poly, color, opacity in polys:
				if inside(sx, sy, poly):
					rgb = blend(rgb, color, opacity)
			i = row + x * 4
			buf[i:i + 3] = bytes(rgb)
			buf[i + 3] = 255
	return bytes(buf)


def box(src, src_size, dst_size):
	acc = [[0, 0, 0, 0] for _ in range(dst_size * dst_size)]
	counts = [0] * (dst_size * dst_size)
	for y in range(src_size):
		dy = min(dst_size - 1, y * dst_size // src_size)
		for x in range(src_size):
			dx = min(dst_size - 1, x * dst_size // src_size)
			s = (y * src_size + x) * 4
			d = dy * dst_size + dx
			acc[d][0] += src[s]
			acc[d][1] += src[s + 1]
			acc[d][2] += src[s + 2]
			acc[d][3] += src[s + 3]
			counts[d] += 1
	out = bytearray(dst_size * dst_size * 4)
	for i, count in enumerate(counts):
		if count == 0:
			continue
		out[i * 4:i * 4 + 4] = bytes(v // count for v in acc[i])
	return bytes(out)


def icon_files():
	names = {
		29: (1, 2, 3),
		40: (1, 2, 3),
		50: (1, 2),
		57: (1, 2),
		60: (1, 2, 3),
		72: (1, 2),
		76: (1, 2),
	}
	for points_size, scales in names.items():
		for scale in scales:
			suffix = "" if scale == 1 else "@%dx" % scale
			yield "AppIcon%dx%d%s.png" % (points_size, points_size, suffix), points_size * scale


def launch_files():
	specs = [
		("Launch-320x480", 320, 480, (1, 2), False),
		("Launch-320x480-Landscape", 320, 480, (1, 2), True),
		("Launch-320x568", 320, 568, (2,), False),
		("Launch-320x568-Landscape", 320, 568, (2,), True),
		("Launch-375x667", 375, 667, (2,), False),
		("Launch-375x667-Landscape", 375, 667, (2,), True),
		("Launch-414x736", 414, 736, (3,), False),
		("Launch-414x736-Landscape", 414, 736, (3,), True),
		("Launch-768x1024", 768, 1024, (1, 2), False),
		("Launch-768x1024-Landscape", 768, 1024, (1, 2), True),
	]
	for name, point_w, point_h, scales, landscape in specs:
		for scale in scales:
			suffix = "" if scale == 1 else "@%dx" % scale
			width, height = point_w * scale, point_h * scale
			if landscape:
				width, height = height, width
			yield "%s%s.png" % (name, suffix), width, height


def main():
	OUT.mkdir(exist_ok=True)
	master = render_icon(512)
	for name, size in icon_files():
		write_png(OUT / name, size, size, box(master, 512, size))
	for name, width, height in launch_files():
		write_png(OUT / name, width, height, solid(width, height, BG))


if __name__ == "__main__":
	main()
