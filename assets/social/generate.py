"""Viltrum social media kit: nano banana 3 (fal.ai) draws the sheet, the real logo is placed by Pillow.

The model redraws logos it is shown, so the logo is pasted into the base canvas, kept out of the
edit mask, and pasted again over the result.

Usage: python assets/social/generate.py [name ...]   (key read from FAL_KEY or ~/.fal_key)
"""
import base64, json, os, pathlib, sys, urllib.request
from io import BytesIO
from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).parent
LOGO = Image.open(HERE.parent / "logo.png").convert("RGBA")
PAPER = (0xF4, 0xF3, 0xEF)
ENDPOINT = "https://fal.run/google/nano-banana-3/edit"

STYLE = (
    "The image already holds the official circular Viltrum logo in the protected area. Keep it untouched and do "
    "not draw any other logo, emblem, monogram or symbol anywhere. "
    "Visual language: a precise engineering datasheet / technical spec sheet. Strictly black and white, "
    "no other colors, no gradients, no glow, no 3D, no photos, no people. Off-white paper (#F4F3EF) with "
    "thin black hairline rules, a faint measurement grid, small tick marks and registration marks; frame the "
    "logo with thin construction lines. Typography: a grotesque sans like Archivo, bold for headlines, plus a "
    "small monospace for labels. All text must be spelled exactly as quoted and nothing else may be written. "
)

# name: (final size, logo box (x, y, side) in final pixels, layout prompt)
ITEMS = {
    "x-header": ((1500, 500), (130, 105, 290),
        "A wide banner. Keep all text inside the middle 70% of the width, right of the logo: the headline "
        "\"A web framework for V that owns the wire.\" and below it in small monospace "
        "\"HTTP/1.1 · HTTP/2 · HTTP/3 · WebSocket · TLS 1.3\"."),
    "linkedin-banner": ((1584, 396), (530, 66, 264),
        "A wide banner. Keep the left quarter empty except grid lines (the profile photo covers it). Right of the "
        "logo: the word \"Viltrum\" large and bold, under it \"A web framework for V that owns the wire.\" "
        "and in small monospace \"github.com/Tuntii/viltrum\"."),
    "github-social": ((1280, 640), (80, 130, 380),
        "A repository card. Right of the logo: \"Viltrum\" large and bold, then \"A web framework for V that owns "
        "the wire.\", then a small monospace spec table with three rows: \"PROTOCOLS  HTTP/1.1 · HTTP/2 · HTTP/3\", "
        "\"ENGINE  one epoll worker per CPU\", \"ALLOCATIONS  zero per request\"."),
    "instagram-post": ((1080, 1080), (335, 175, 410),
        "A square poster. Below the logo: \"Viltrum\" bold, then \"A web framework for V that owns the wire.\". "
        "Bottom edge in small monospace: \"github.com/Tuntii/viltrum\"."),
    "instagram-story": ((1080, 1920), (330, 330, 420),
        "A tall poster. Keep the top 250px and bottom 300px free of text. Below the logo: \"Viltrum\" bold, "
        "\"A web framework for V that owns the wire.\". Lower third: a monospace spec list with \"HTTP/1.1\", "
        "\"HTTP/2\", \"HTTP/3\", \"WebSocket\", \"TLS 1.3\" on separate lines, each with a hairline rule."),
}


def key():
    k = os.environ.get("FAL_KEY") or (pathlib.Path.home() / ".fal_key").read_text().strip()
    assert k, "no fal key"
    return k


def paste_logo(img, box):
    x, y, s = box
    logo = LOGO.resize((s, s), Image.LANCZOS)
    img.paste(logo, (x, y), logo)
    return img


def data_uri(img):
    buf = BytesIO(); img.save(buf, "PNG")
    return "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode()


def render(name, size, box, prompt):
    base = paste_logo(Image.new("RGB", size, PAPER), box)
    x, y, s = box
    mask = Image.new("L", size, 255)
    ImageDraw.Draw(mask).ellipse((x - 4, y - 4, x + s + 4, y + s + 4), fill=0)  # logo stays as is
    body = {
        "prompt": STYLE + prompt,
        "image_urls": [data_uri(base)], "mask_url": data_uri(mask),
        "resolution": "2K", "output_format": "png", "thinking_level": "high", "num_images": 1,
    }
    req = urllib.request.Request(ENDPOINT, json.dumps(body).encode(),
                                 {"Authorization": "Key " + key(), "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=600) as r:
        out = json.load(r)
    url = out["images"][0]["url"]
    data = urllib.request.urlopen(url, timeout=120).read() if url.startswith("http") else \
        base64.b64decode(url.split(",", 1)[1])
    print(f"{name}: cost ${out.get('usage', {}).get('cost', '?')}")
    return Image.open(BytesIO(data)).convert("RGB")


def fit(img, size):
    """Center-crop to the target ratio, then resize."""
    tw, th = size
    w, h = img.size
    if w / h > tw / th:
        nw = round(h * tw / th); img = img.crop(((w - nw) // 2, 0, (w - nw) // 2 + nw, h))
    else:
        nh = round(w * th / tw); img = img.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
    return img.resize(size, Image.LANCZOS)


def avatar():
    """Profile picture: the logo itself on the kit's paper color, no model call."""
    paste_logo(Image.new("RGB", (800, 800), PAPER), (80, 80, 640)).save(HERE / "avatar.png")


if __name__ == "__main__":
    assert fit(Image.new("RGB", (2000, 500)), (1500, 500)).size == (1500, 500)
    names = sys.argv[1:] or [*ITEMS, "avatar"]
    for n in names:
        if n == "avatar":
            avatar(); continue
        size, box, prompt = ITEMS[n]
        raw = render(n, size, box, prompt)
        raw.save(HERE / f"raw-{n}.png")
        paste_logo(fit(raw, size), box).save(HERE / f"{n}.png")
