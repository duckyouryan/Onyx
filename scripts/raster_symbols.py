#!/usr/bin/env python3
import re
import struct
import zlib
from pathlib import Path

SRC = Path.home() / "playground/sf-symbols/regular"
OUT = Path(__file__).resolve().parents[1] / "Resources" / "keys"
SIZE = 128
COLOR = (0xCF, 0xCF, 0xCF, 255)
NAMES = [
	"shift", "capslock", "control", "option", "command", "fn",
	"delete.left", "delete.right", "arrow.turn.down.left",
	"arrow.left", "arrow.right", "arrow.up", "arrow.down",
	"arrow.left.to.line", "arrow.right.to.line", "arrow.up.to.line", "arrow.down.to.line",
	# No arrowtriangle.*.fill in sf-symbols/regular. These are outlines; main() keeps the outer contour.
	"arrowtriangle.up", "arrowtriangle.down", "arrowtriangle.left", "arrowtriangle.right",
	"globe", "touchid", "sun.min", "sun.max",
	"backward", "playpause", "forward",
	"speaker.wave.1", "speaker.wave.2", "speaker.wave.3", "speaker",
]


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


def tokens(d):
	return re.findall(r"[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?", d)


def num(tok):
	return float(tok)


def cubic(p0, p1, p2, p3, steps=10):
	pts = []
	for i in range(1, steps + 1):
		t = i / steps
		u = 1 - t
		x = u*u*u*p0[0] + 3*u*u*t*p1[0] + 3*u*t*t*p2[0] + t*t*t*p3[0]
		y = u*u*u*p0[1] + 3*u*u*t*p1[1] + 3*u*t*t*p2[1] + t*t*t*p3[1]
		pts.append((x, y))
	return pts


def quad(p0, p1, p2, steps=8):
	return cubic(p0, (p0[0] + 2/3*(p1[0]-p0[0]), p0[1] + 2/3*(p1[1]-p0[1])),
		(p2[0] + 2/3*(p1[0]-p2[0]), p2[1] + 2/3*(p1[1]-p2[1])), p2, steps)


def parse_paths(text):
	vb = re.search(r'viewBox="([^"]+)"', text)
	vals = [float(v) for v in vb.group(1).split()]
	minx, miny, vw, vh = vals
	contours = []
	for d in re.findall(r'\bd="([^"]+)"', text):
		toks = tokens(d)
		i = 0
		cmd = None
		cx = cy = 0.0
		sx = sy = 0.0
		prev_c = None
		cur = []
		def take(k):
			nonlocal i
			out = [num(toks[i + j]) for j in range(k)]
			i += k
			return out
		while i < len(toks):
			if re.match(r"[A-Za-z]", toks[i]):
				cmd = toks[i]
				i += 1
				if cmd in "Zz":
					if len(cur) > 2:
						contours.append(cur)
					cur = []
					cx, cy = sx, sy
					continue
			if cmd in "Mm":
				x, y = take(2)
				if cmd == "m":
					x += cx
					y += cy
				if cur:
					contours.append(cur)
				cur = [(x, y)]
				cx, cy = sx, sy = x, y
				cmd = "L" if cmd == "M" else "l"
				prev_c = None
			elif cmd in "Ll":
				x, y = take(2)
				if cmd == "l":
					x += cx
					y += cy
				cur.append((x, y))
				cx, cy = x, y
				prev_c = None
			elif cmd in "Hh":
				x = take(1)[0]
				if cmd == "h":
					x += cx
				cur.append((x, cy))
				cx = x
			elif cmd in "Vv":
				y = take(1)[0]
				if cmd == "v":
					y += cy
				cur.append((cx, y))
				cy = y
			elif cmd in "Cc":
				x1, y1, x2, y2, x, y = take(6)
				if cmd == "c":
					x1 += cx; y1 += cy; x2 += cx; y2 += cy; x += cx; y += cy
				cur.extend(cubic((cx, cy), (x1, y1), (x2, y2), (x, y)))
				prev_c = (x2, y2)
				cx, cy = x, y
			elif cmd in "Ss":
				x2, y2, x, y = take(4)
				if cmd == "s":
					x2 += cx; y2 += cy; x += cx; y += cy
				if prev_c:
					x1 = 2*cx - prev_c[0]
					y1 = 2*cy - prev_c[1]
				else:
					x1, y1 = cx, cy
				cur.extend(cubic((cx, cy), (x1, y1), (x2, y2), (x, y)))
				prev_c = (x2, y2)
				cx, cy = x, y
			elif cmd in "Qq":
				x1, y1, x, y = take(4)
				if cmd == "q":
					x1 += cx; y1 += cy; x += cx; y += cy
				cur.extend(quad((cx, cy), (x1, y1), (x, y)))
				cx, cy = x, y
				prev_c = None
			else:
				break
		if len(cur) > 2:
			contours.append(cur)
	return contours, minx, miny, vw, vh


def fill(contours, minx, miny, vw, vh, size, span_base=None):
	pad = 0.08
	span = (span_base if span_base else max(vw, vh)) * (1 + pad * 2)
	ox = minx - (span - vw) / 2
	oy = miny - (span - vh) / 2
	scale = (size - 1) / span
	buf = bytearray(size * size * 4)
	edges = []
	for poly in contours:
		n = len(poly)
		for i in range(n):
			x0, y0 = poly[i]
			x1, y1 = poly[(i + 1) % n]
			y0 = (y0 - oy) * scale
			y1 = (y1 - oy) * scale
			x0 = (x0 - ox) * scale
			x1 = (x1 - ox) * scale
			if y0 == y1:
				continue
			if y0 > y1:
				x0, y0, x1, y1 = x1, y1, x0, y0
				wind = -1
			else:
				wind = 1
			edges.append((y0, y1, x0, x1, wind))
	for y in range(size):
		ys = y + 0.5
		hits = []
		for y0, y1, x0, x1, wind in edges:
			if y0 <= ys < y1:
				t = (ys - y0) / (y1 - y0)
				hits.append((x0 + t * (x1 - x0), wind))
		hits.sort()
		w = 0
		prev = None
		for x, wind in hits:
			if w and prev is not None:
				a = max(0, int(prev))
				b = min(size, int(x) + 1)
				for xi in range(a, b):
					i = (y * size + xi) * 4
					buf[i:i+4] = bytes(COLOR)
			w += wind
			prev = x
	return bytes(buf)


def contour_area(poly):
	area = 0.0
	n = len(poly)
	for i in range(n):
		x0, y0 = poly[i]
		x1, y1 = poly[(i + 1) % n]
		area += x0 * y1 - x1 * y0
	return abs(area) * 0.5


# arrowtriangle.up.fill does not exist. The regular glyph is a ring; the outer contour is the filled triangle.
FILLED_OUTER = {
	"arrowtriangle.up",
	"arrowtriangle.down",
	"arrowtriangle.left",
	"arrowtriangle.right",
}


# Fn-layer icons share one scale so their relative sizes survive:
# sun.max is bigger than sun.min, speaker.wave.3 is wider than wave.1.
UNIFORM_SCALE = {
	"sun.min", "sun.max",
	"backward", "playpause", "forward",
	"speaker", "speaker.wave.1", "speaker.wave.2", "speaker.wave.3",
}


def main():
	OUT.mkdir(parents=True, exist_ok=True)
	parsed = {}
	for name in NAMES:
		text = (SRC / (name + ".svg")).read_text()
		parsed[name] = parse_paths(text)
	uniform_span = max(max(box[2], box[3]) for name, (_, *box) in parsed.items() if name in UNIFORM_SCALE)
	for name in NAMES:
		contours, *box = parsed[name]
		if name in FILLED_OUTER and len(contours) > 1:
			contours = [max(contours, key=contour_area)]
		png = fill(contours, *box, SIZE, span_base=uniform_span if name in UNIFORM_SCALE else None)
		out = OUT / (name.replace(".", "_") + ".png")
		write_png(out, SIZE, SIZE, png)
		print(out.name, len(contours))


if __name__ == "__main__":
	main()
