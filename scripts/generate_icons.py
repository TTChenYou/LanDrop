from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw


PROJECT_ROOT = Path(__file__).resolve().parent.parent
SOURCE = PROJECT_ROOT / "assets" / "brand" / "landrop_icon_source.png"

WINDOWS_ICON_SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)
ANDROID_ICONS = {
    "mipmap-mdpi/ic_launcher.png": 48,
    "mipmap-hdpi/ic_launcher.png": 72,
    "mipmap-xhdpi/ic_launcher.png": 96,
    "mipmap-xxhdpi/ic_launcher.png": 144,
    "mipmap-xxxhdpi/ic_launcher.png": 192,
}
IOS_ICONS = {
    "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}


def resized(image: Image.Image, size: int) -> Image.Image:
    return image.resize((size, size), Image.Resampling.LANCZOS)


def save_png(image: Image.Image, destination: Path, size: int) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    resized(image, size).convert("RGB").save(destination, optimize=True)


def save_ico(image: Image.Image, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    image.convert("RGBA").save(
        destination,
        format="ICO",
        sizes=[(size, size) for size in WINDOWS_ICON_SIZES],
        bitmap_format="bmp",
    )


def make_tray_icon() -> Image.Image:
    size = 256
    tray = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(tray)
    draw.rounded_rectangle(
        (8, 8, size - 8, size - 8),
        radius=56,
        fill=(8, 42, 139, 255),
    )

    white = (255, 255, 255, 255)
    cyan = (0, 211, 255, 255)
    line_width = 28
    draw.line((52, 92, 188, 92), fill=white, width=line_width)
    draw.polygon(((188, 52), (228, 92), (188, 132)), fill=white)
    draw.line((204, 164, 68, 164), fill=cyan, width=line_width)
    draw.polygon(((68, 124), (28, 164), (68, 204)), fill=cyan)
    return tray


def main() -> None:
    if not SOURCE.exists():
        raise FileNotFoundError(f"Icon source does not exist: {SOURCE}")

    with Image.open(SOURCE) as source:
        icon = source.convert("RGB")
        if icon.width != icon.height:
            edge = min(icon.size)
            left = (icon.width - edge) // 2
            top = (icon.height - edge) // 2
            icon = icon.crop((left, top, left + edge, top + edge))

        save_png(icon, PROJECT_ROOT / "assets" / "landrop_icon.png", 512)
        save_ico(icon, PROJECT_ROOT / "assets" / "app_icon.ico")
        save_ico(make_tray_icon(), PROJECT_ROOT / "assets" / "tray_icon.ico")
        save_ico(
            icon,
            PROJECT_ROOT / "windows" / "runner" / "resources" / "app_icon.ico",
        )

        android_root = PROJECT_ROOT / "android" / "app" / "src" / "main" / "res"
        for relative_path, size in ANDROID_ICONS.items():
            save_png(icon, android_root / relative_path, size)

        ios_root = (
            PROJECT_ROOT
            / "ios"
            / "Runner"
            / "Assets.xcassets"
            / "AppIcon.appiconset"
        )
        for file_name, size in IOS_ICONS.items():
            save_png(icon, ios_root / file_name, size)

    print("Generated Windows, Android, iOS, in-app, and tray icons.")


if __name__ == "__main__":
    main()
