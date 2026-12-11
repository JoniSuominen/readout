#!/usr/bin/env python3
"""Compose captioned 6.9-inch App Store images (1320 x 2868) for Readout.

Usage: compose-app-store-images.py RAW_DIR WIDGET_DIR OUT_DIR

RAW_DIR holds simulator screenshots named <screen>-<light|dark>.png, and
WIDGET_DIR the transparent widget renders <canvas>-<light|dark>.png. Both come
from the App Store screenshots workflow. Needs Pillow.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

WIDTH, HEIGHT = 1320, 2868
MARGIN = 100
TOP = 210
# Screens start here, so every phone screen runs off the bottom edge alike.
SCREEN_TOP = 640

# Indigo matches the app's tint.
THEMES = {
    "light": ((88, 86, 214), (40, 36, 120)),
    "dark": ((28, 28, 46), (8, 8, 16)),
}

# (output name, source, theme, headline, subline)
SLIDES = [
    ("1-widgets", "widgets", "light", "Your day in one widget",
     "Weather, UV, health and your next event, side by side."),
    ("2-today", "today-light", "light", "Everything at a glance",
     "UV index, sleep, steps and what's next."),
    ("3-layouts", "widgets-light", "light", "Design your own layout",
     "Choose the tiles and sizes for every widget."),
    ("4-privacy", "sources-light", "light", "No account. No ads.",
     "Health and calendar data stay on your iPhone."),
    ("5-dark", "today-dark", "dark", "Made for Dark Mode",
     "Easy on the eyes, day and night."),
]

FONT_CANDIDATES = {
    "bold": [
        ("/System/Library/Fonts/SFNS.ttf", "Bold"),
        ("/System/Library/Fonts/HelveticaNeue.ttc", 1),
        ("C:/Windows/Fonts/segoeuib.ttf", None),
    ],
    "regular": [
        ("/System/Library/Fonts/SFNS.ttf", "Regular"),
        ("/System/Library/Fonts/HelveticaNeue.ttc", 0),
        ("C:/Windows/Fonts/segoeui.ttf", None),
    ],
}


def font(weight, size):
    for path, variant in FONT_CANDIDATES[weight]:
        if not Path(path).exists():
            continue
        if isinstance(variant, int):
            return ImageFont.truetype(path, size, index=variant)
        face = ImageFont.truetype(path, size)
        if variant:
            try:
                face.set_variation_by_name(variant)
            except (OSError, ValueError):
                pass
        return face
    return ImageFont.load_default(size)


def gradient(theme):
    top, bottom = THEMES[theme]
    column = Image.new("RGB", (1, HEIGHT))
    for y in range(HEIGHT):
        t = y / (HEIGHT - 1)
        column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return column.resize((WIDTH, HEIGHT))


def wrap(draw, text, face, width):
    lines, line = [], ""
    for word in text.split():
        candidate = f"{line} {word}".strip()
        if draw.textlength(candidate, font=face) <= width or not line:
            line = candidate
        else:
            lines.append(line)
            line = word
    return lines + [line]


def caption(canvas, headline, subline):
    """Draws centered text and returns the y below it."""
    draw = ImageDraw.Draw(canvas)
    y = TOP
    for text, face, gap in ((headline, font("bold", 100), 18), (subline, font("regular", 56), 14)):
        for line in wrap(draw, text, face, WIDTH - 2 * MARGIN):
            box = draw.textbbox((0, 0), line, font=face)
            draw.text(((WIDTH - (box[2] - box[0])) / 2, y), line, font=face, fill="white")
            y += box[3] - box[1] + gap
        y += 36
    return y


def rounded(image, radius):
    mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *image.size), radius, fill=255)
    out = image.convert("RGBA")
    out.putalpha(mask)
    return out


def paste_with_shadow(canvas, image, position, radius=0):
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    alpha = image.split()[-1].point(lambda a: a * 0.45)
    shadow.paste(Image.new("RGBA", image.size, (0, 0, 0, 255)), (position[0], position[1] + 24), alpha)
    shadow = shadow.filter(ImageFilter.GaussianBlur(36))
    canvas.alpha_composite(shadow)
    canvas.alpha_composite(image, position)


def screen_slide(raw, theme, headline, subline):
    canvas = gradient(theme).convert("RGBA")
    y = max(caption(canvas, headline, subline) + 30, SCREEN_TOP)
    width = WIDTH - 2 * 130
    shot = raw.convert("RGB")
    shot = shot.resize((width, round(shot.height * width / shot.width)), Image.LANCZOS)
    # The phone screen runs off the bottom edge, so only the top corners show.
    paste_with_shadow(canvas, rounded(shot, 72), ((WIDTH - width) // 2, y))
    return canvas


def widget_slide(widgets, theme, headline, subline):
    canvas = gradient(theme).convert("RGBA")
    y = caption(canvas, headline, subline) + 50
    width = WIDTH - 2 * MARGIN
    for name in ("medium-light", "large-dark"):
        widget = widgets[name]
        widget = widget.resize((width, round(widget.height * width / widget.width)), Image.LANCZOS)
        paste_with_shadow(canvas, widget.convert("RGBA"), (MARGIN, y))
        y += widget.height + 70
    return canvas


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    raw_dir, widget_dir, out_dir = (Path(arg) for arg in sys.argv[1:])
    out_dir.mkdir(parents=True, exist_ok=True)
    widgets = {path.stem: Image.open(path) for path in widget_dir.glob("*.png")}
    for name, source, theme, headline, subline in SLIDES:
        if source == "widgets":
            image = widget_slide(widgets, theme, headline, subline)
        else:
            image = screen_slide(Image.open(raw_dir / f"{source}.png"), theme, headline, subline)
        # App Store Connect rejects screenshots with an alpha channel.
        image.convert("RGB").save(out_dir / f"{name}.png", optimize=True)
        print(f"wrote {out_dir / name}.png")


if __name__ == "__main__":
    main()
