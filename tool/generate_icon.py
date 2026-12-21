"""Генератор иконки «Строфы»: крест, переходящий в две ноты.

Рисует мастер-иконку 1024×1024 (и полноформатную версию для iOS) в
монохромной палитре приложения. Требуется Pillow.

    python tool/generate_icon.py
"""

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SIZE = 1024
SCALE = 4
CANVAS = SIZE * SCALE


def lerp(a: int, b: int, t: float) -> int:
    return round(a + (b - a) * t)


def vertical_gradient(size: int, top: tuple[int, int, int], bottom: tuple[int, int, int]) -> Image.Image:
    img = Image.new("RGB", (1, size))
    px = img.load()
    for y in range(size):
        t = y / max(1, size - 1)
        px[0, y] = (lerp(top[0], bottom[0], t), lerp(top[1], bottom[1], t), lerp(top[2], bottom[2], t))
    return img.resize((size, size))


def rounded_mask(size: int, radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return mask


def build_background(size: int, rounded: bool) -> Image.Image:
    bg = vertical_gradient(size, (14, 14, 16), (36, 36, 40)).convert("RGBA")

    # Мягкий верхний блик.
    glow = Image.new("L", (size, size), 0)
    gd = ImageDraw.Draw(glow)
    gd.ellipse((-size * 0.25, -size * 0.45, size * 1.25, size * 0.55), fill=60)
    glow = glow.filter(ImageFilter.GaussianBlur(size // 7))
    light = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    light.putalpha(glow)
    bg = Image.alpha_composite(bg, light)

    if rounded:
        # Тонкая светлая окантовка по краю, чтобы иконка не сливалась с тёмными панелями.
        rim = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        rd = ImageDraw.Draw(rim)
        rd.rounded_rectangle(
            (2, 2, size - 3, size - 3),
            radius=round(size * 0.22),
            outline=(255, 255, 255, 34),
            width=round(size * 0.006),
        )
        bg = Image.alpha_composite(bg, rim)
        bg.putalpha(rounded_mask(size, round(size * 0.22)))
    return bg


def glyph_mask(size: int) -> Image.Image:
    """Белый силуэт: вертикальная стойка креста переходит в бим-ноты."""
    s = size / 1024.0
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)

    def rrect(x0: float, y0: float, x1: float, y1: float, r: float) -> None:
        d.rounded_rectangle((round(x0 * s), round(y0 * s), round(x1 * s), round(y1 * s)), radius=round(r * s), fill=255)

    # Вертикальная стойка креста (она же стойка первой ноты).
    rrect(348, 168, 460, 828, 26)
    # Перекладина креста: продолжается вправо как наклонный бим второй ноты.
    rrect(188, 372, 470, 482, 24)
    d.polygon(
        [
            (round(440 * s), round(372 * s)),
            (round(838 * s), round(318 * s)),
            (round(838 * s), round(428 * s)),
            (round(440 * s), round(482 * s)),
        ],
        fill=255,
    )
    # Вторая стойка (от наклонного бима вниз).
    rrect(726, 350, 838, 800, 26)

    # Наклонённые овальные головки нот.
    def note_head(cx: float, cy: float, rx: float, ry: float, angle: float) -> None:
        w, h = round(rx * 2 * s), round(ry * 2 * s)
        head = Image.new("L", (w * 2, h * 2), 0)
        ImageDraw.Draw(head).ellipse((w // 2, h // 2, w // 2 + w - 1, h // 2 + h - 1), fill=255)
        head = head.rotate(angle, resample=Image.BICUBIC, expand=False)
        px = round(cx * s - head.width / 2)
        py = round(cy * s - head.height / 2)
        mask.paste(255, (px, py), head)

    note_head(330, 812, 100, 72, -22)
    note_head(712, 792, 100, 72, -22)
    return mask


def build_icon(size: int, rounded: bool = True) -> Image.Image:
    canvas = size * SCALE
    bg = build_background(canvas, rounded)
    mask = glyph_mask(canvas)

    # Мягкая тень под знаком.
    shadow = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    shadow.putalpha(mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(canvas * 0.018))
    shadow_layer = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    shadow_layer.paste((0, 0, 0, 130), (0, round(canvas * 0.018)), shadow.getchannel("A"))
    out = Image.alpha_composite(bg, shadow_layer)

    # Знак: белый с лёгким переходом к светло-серому книзу.
    white = vertical_gradient(canvas, (255, 255, 255), (208, 208, 214)).convert("RGBA")
    glyph = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    glyph.paste(white, (0, 0), mask)
    out = Image.alpha_composite(out, glyph)

    return out.resize((size, size), Image.LANCZOS)


def save_all() -> None:
    master = build_icon(SIZE, rounded=True)
    master.save(ROOT / "assets/branding/app_icon.png")
    master.save(ROOT / "assets/branding/app_icon_256.png")

    # Windows ICO.
    master.save(
        ROOT / "windows/runner/resources/app_icon.ico",
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )

    # Android mipmaps.
    android = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    res = ROOT / "android/app/src/main/res"
    for folder, px in android.items():
        master.resize((px, px), Image.LANCZOS).save(res / folder / "ic_launcher.png")

    # iOS: без прозрачности и скруглений (система маскирует сама).
    ios_master = build_icon(SIZE, rounded=False).convert("RGB")
    ios_dir = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for path in ios_dir.glob("Icon-App-*.png"):
        img = Image.open(path)
        w, h = img.size
        img.close()
        ios_master.resize((w, h), Image.LANCZOS).save(path)

    # macOS.
    mac_dir = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for path in mac_dir.glob("app_icon_*.png"):
        img = Image.open(path)
        w, h = img.size
        img.close()
        master.resize((w, h), Image.LANCZOS).save(path)


if __name__ == "__main__":
    save_all()
    print("Icons generated")
