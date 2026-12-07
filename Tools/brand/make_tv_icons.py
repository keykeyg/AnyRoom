#!/usr/bin/env python3
"""Draws Anyroom's Apple TV icons and top-shelf images into the app's brand assets.

Design: an open doorway (any room) with a play button in it, over a deep blue-to-teal background.
High contrast white on dark, so it reads without relying on color. Layers for the tvOS parallax icon:
Back (opaque gradient), Middle (soft doorway glow), Front (doorway outline + play button).

    python3 Tools/brand/make_tv_icons.py
"""
import json
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), "..", "..", "Apps", "Stratix", "Stratix", "Assets.xcassets",
                    "App Icon & Top Shelf Image.brandassets")
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
SS = 4  # supersampling for smooth edges

TOP = (16, 22, 58)       # deep indigo
BOTTOM = (8, 110, 122)   # teal
WHITE = (255, 255, 255, 255)


def gradient(w, h):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = min(1.0, max(0.0, (x / w) * 0.35 + (y / h) * 0.65))
            px[x, y] = tuple(int(TOP[i] + (BOTTOM[i] - TOP[i]) * t) for i in range(3))
    return img


def gradient_fast(w, h):
    # Build at low resolution, then scale up: gradients have no detail to lose.
    small = gradient(max(2, w // 8), max(2, h // 8))
    return small.resize((w, h), Image.BILINEAR)


def door_box(w, h, scale=1.0, cx=None):
    dh = h * 0.62 * scale
    dw = dh * 0.62
    cx = w / 2 if cx is None else cx
    cy = h / 2
    return (cx - dw / 2, cy - dh / 2, cx + dw / 2, cy + dh / 2)


def draw_door(draw, box, width, fill=None, outline=WHITE):
    x0, y0, x1, y1 = box
    r = (x1 - x0) / 2
    # Arched doorway: half circle on top of a rectangle.
    if fill:
        draw.pieslice((x0, y0, x1, y0 + 2 * r), 180, 360, fill=fill)
        draw.rectangle((x0, y0 + r, x1, y1), fill=fill)
    if outline:
        draw.arc((x0, y0, x1, y0 + 2 * r), 180, 360, fill=outline, width=width)
        draw.line((x0 + width / 2, y0 + r, x0 + width / 2, y1), fill=outline, width=width)
        draw.line((x1 - width / 2, y0 + r, x1 - width / 2, y1), fill=outline, width=width)
        draw.line((x0 - width, y1 - width / 2, x1 + width, y1 - width / 2), fill=outline, width=width)


def draw_play(draw, box):
    x0, y0, x1, y1 = box
    w = x1 - x0
    cx = (x0 + x1) / 2 + w * 0.05
    cy = y0 + (y1 - y0) * 0.58
    s = w * 0.42
    draw.polygon([(cx - s * 0.45, cy - s * 0.55), (cx - s * 0.45, cy + s * 0.55), (cx + s * 0.6, cy)], fill=WHITE)


def layer(w, h, kind, door_scale=1.0, door_cx=None):
    W, H = w * SS, h * SS
    if kind == "back":
        return gradient_fast(w, h)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    box = door_box(W, H, door_scale, None if door_cx is None else door_cx * SS)
    if kind == "middle":
        d2 = ImageDraw.Draw(img)
        draw_door(d2, box, 0, fill=(255, 255, 255, 46), outline=None)
        img = img.filter(ImageFilter.GaussianBlur(W * 0.012))
    else:  # front
        stroke = max(2, int((box[2] - box[0]) * 0.07))
        draw_door(d, box, stroke)
        draw_play(d, box)
    return img.resize((w, h), Image.LANCZOS)


def save(img, folder, name):
    os.makedirs(folder, exist_ok=True)
    img.save(os.path.join(folder, name), optimize=True)


def write_json(folder, data):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump(data, f, indent=2)


INFO = {"author": "xcode", "version": 1}


def imagestack(name, sizes):
    """sizes: list of (scale, w, h)."""
    stack = os.path.join(ROOT, f"{name}.imagestack")
    layers = ["Front", "Middle", "Back"]
    write_json(stack, {"info": INFO, "layers": [{"filename": f"{l}.imagestacklayer"} for l in layers]})
    for l in layers:
        ldir = os.path.join(stack, f"{l}.imagestacklayer")
        idir = os.path.join(ldir, "Content.imageset")
        write_json(ldir, {"info": INFO})
        images = []
        for scale, w, h in sizes:
            fn = f"{l.lower()}{'' if scale == '1x' else '@' + scale}.png"
            save(layer(w, h, l.lower()), idir, fn)
            images.append({"filename": fn, "idiom": "tv", "scale": scale})
        write_json(idir, {"images": images, "info": INFO})


def top_shelf(name, sizes):
    idir = os.path.join(ROOT, f"{name}.imageset")
    images = []
    for scale, w, h in sizes:
        bg = gradient_fast(w, h).convert("RGBA")
        door_cx = w * 0.16
        front = layer(w, h, "front", door_scale=0.85, door_cx=door_cx)
        mid = layer(w, h, "middle", door_scale=0.85, door_cx=door_cx)
        img = Image.alpha_composite(Image.alpha_composite(bg, mid), front)
        d = ImageDraw.Draw(img)
        title = ImageFont.truetype(FONT, int(h * 0.2))
        sub = ImageFont.truetype(FONT.replace("-Bold", ""), int(h * 0.075))
        tx = w * 0.27
        d.text((tx, h * 0.27), "Anyroom", font=title, fill=WHITE)
        d.text((tx, h * 0.56), "Your Xbox and PlayStation, in any room.", font=sub, fill=(230, 240, 245, 255))
        fn = f"topshelf{'' if scale == '1x' else '@' + scale}.png"
        save(img.convert("RGB"), idir, fn)
        images.append({"filename": fn, "idiom": "tv", "scale": scale})
    write_json(idir, {"images": images, "info": INFO})


def ios_icon():
    """Single 1024x1024 iPhone icon (Xcode makes every size from it). Opaque, no transparency."""
    w = h = 1024
    img = Image.alpha_composite(Image.alpha_composite(gradient_fast(w, h).convert("RGBA"),
                                                      layer(w, h, "middle", door_scale=1.05)),
                                layer(w, h, "front", door_scale=1.05))
    folder = os.path.join(ROOT, "..", "AppIcon.appiconset")
    save(img.convert("RGB"), folder, "icon-1024.png")
    write_json(folder, {"images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios",
                                    "size": "1024x1024"}], "info": INFO})


if __name__ == "__main__":
    import shutil
    for entry in os.listdir(ROOT):
        p = os.path.join(ROOT, entry)
        if os.path.isdir(p):
            shutil.rmtree(p)
    imagestack("App Icon - App Store", [("1x", 1280, 768)])
    imagestack("App Icon", [("1x", 400, 240), ("2x", 800, 480)])
    top_shelf("Top Shelf Image", [("1x", 1920, 720), ("2x", 3840, 1440)])
    top_shelf("Top Shelf Image Wide", [("1x", 2320, 720), ("2x", 4640, 1440)])
    ios_icon()
    print("icons written to", os.path.normpath(ROOT))
