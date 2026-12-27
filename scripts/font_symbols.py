#!/usr/bin/env python3
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "Resources" / "keys"
FONT = ImageFont.truetype(str(ROOT / "Resources" / "SFCompactText-Regular.otf"), 400)
GLYPHS = {"keyboard": 0x1001F3, "power": 0x1001A8, "restart": 0x100148, "moon": 0x1001B9, "lock": 0x1003A0, "xmark_circle": 0x100050}


def save(name, mask):
	mask = mask.crop(mask.getbbox())
	span = int(max(mask.size) * 1.16)
	square = Image.new("L", (span, span), 0)
	square.paste(mask, ((span - mask.width) // 2, (span - mask.height) // 2))
	alpha = square.resize((128, 128), Image.LANCZOS)
	image = Image.new("RGBA", (128, 128), (0xCF, 0xCF, 0xCF, 0))
	image.putalpha(alpha)
	image.save(OUT / (name + ".png"))


for name, code in GLYPHS.items():
	mask = Image.new("L", (900, 900), 0)
	ImageDraw.Draw(mask).text((450, 450), chr(code), font=FONT, fill=255, anchor="mm")
	save(name, mask)

mask = Image.new("L", (400, 320), 0)
draw = ImageDraw.Draw(mask)
draw.rounded_rectangle((10, 10, 390, 310), radius=55, outline=255, width=30)
draw.line((25, 215, 375, 215), fill=255, width=24)
draw.line((200, 215, 200, 295), fill=255, width=24)
save("trackpad", mask)
