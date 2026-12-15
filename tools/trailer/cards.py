"""Draws the trailer's text overlays (1920x1080 transparent PNGs)."""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = sys.argv[1]
BOLD = "/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf"
BLACK = "/usr/share/fonts/opentype/inter/InterDisplay-Black.otf"
ORANGE = (255, 170, 51, 255)
W, H = 1920, 1080


def card(name, text, size, font, colour, y, sub=None):
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    f = ImageFont.truetype(font, size)
    d = ImageDraw.Draw(img)
    tw = d.textlength(text, font=f)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.text(((W - tw) / 2, y), text, font=f, fill=(0, 0, 0, 230))
    if sub:
        fs = ImageFont.truetype(BOLD, 44)
        sw = sd.textlength(sub, font=fs)
        sd.text(((W - sw) / 2, y + size * 1.35), sub, font=fs, fill=(0, 0, 0, 230))
    shadow = shadow.filter(ImageFilter.GaussianBlur(14))
    img = Image.alpha_composite(img, shadow)
    img = Image.alpha_composite(img, shadow)
    d = ImageDraw.Draw(img)
    d.text(((W - tw) / 2, y), text, font=f, fill=colour)
    if sub:
        fs = ImageFont.truetype(BOLD, 44)
        sw = d.textlength(sub, font=fs)
        d.text(((W - sw) / 2, y + size * 1.35), sub, font=fs, fill=(230, 225, 215, 255))
    img.save(f"{OUT}/{name}.png")


WHITE = (240, 236, 228, 255)
LINES = ["Graywell. Year nine.", "The hives woke.", "One keeper. One beacon.",
         "They learn where they die.", "They come back smarter.", "Survive eight nights."]
for k, line in enumerate(LINES):
    card(f"c{k + 1}", line, 96, BOLD, WHITE, 800)
card("title", "GRAYWELL", 230, BLACK, ORANGE, 380)
