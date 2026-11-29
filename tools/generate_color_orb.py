"""Draw the built-in orb with Pillow. Run py tools/generate_color_orb.py."""

import argparse
from math import hypot, sqrt
from pathlib import Path

from PIL import Image, ImageDraw


OUTPUT = Path(__file__).resolve().parents[1] / "developer/assets/atlas/interaction/color_orb.png"
SIZE = 128
SUPERSAMPLE = 4


def draw_orb():
    resolution = SIZE * SUPERSAMPLE
    orb = Image.new("RGBA", (resolution, resolution))
    pixels = orb.load()
    # Units are final texels. A five-texel rim is still legible at quarter scale.
    outer_radius, body_radius, halo_radius = 48, 43, 63
    for y in range(resolution):
        dy = (y + 0.5) / SUPERSAMPLE - SIZE / 2
        for x in range(resolution):
            dx = (x + 0.5) / SUPERSAMPLE - SIZE / 2
            distance = hypot(dx, dy)
            if distance <= body_radius:
                # Surface normal on a sphere, lit from the upper left.
                nx, ny = dx / body_radius, dy / body_radius
                nz = sqrt(max(0, 1 - nx * nx - ny * ny))
                light = max(0, -0.42 * nx - 0.57 * ny + 0.71 * nz)
                shade = round(92 + 148 * light)
                pixels[x, y] = (shade, shade, shade, 255)
            elif distance <= outer_radius:
                pixels[x, y] = (25, 25, 25, 255)
            elif distance < halo_radius:
                falloff = (halo_radius - distance) / (halo_radius - outer_radius)
                pixels[x, y] = (226, 226, 226, round(72 * falloff ** 2))

    # A small specular reflection sells the curved surface at 32 px. Keep
    # every layer neutral so multiplying by the channel swatch supplies the hue.
    draw = ImageDraw.Draw(orb)
    draw.ellipse(tuple(edge * SUPERSAMPLE for edge in (38, 38, 55, 48)), fill=(252, 252, 252, 255))
    return orb.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    draw_orb().save(args.output, format="PNG", compress_level=9)


if __name__ == "__main__":
    main()
