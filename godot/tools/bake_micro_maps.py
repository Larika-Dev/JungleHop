"""Bake the tiling millimetre micro-detail maps in godot/assets/textures/micro/.

Every map covers TILE_M metres (20 cm) at 1024 px, so one texel is about 0.2 mm. All noise is built
in the frequency domain, so each map tiles seamlessly. Channels (all linear, not sRGB):
  R, G  tangent-space normal x / y (0.5 = flat)
  B     cavity: albedo multiplier, 1 on peaks, darker in pores, joints and grain
  A     roughness multiplier (around 0.95)
Run: python3 godot/tools/bake_micro_maps.py   (numpy + Pillow; deterministic)
"""
import os
import numpy as np
from PIL import Image

N = 1024
TILE_M = 0.2
TEXEL_MM = TILE_M * 1000.0 / N          # ~0.195 mm
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures", "micro")
rng = np.random.default_rng(1795)

fy = np.fft.fftfreq(N)[:, None] / TEXEL_MM   # cycles per mm
fx = np.fft.fftfreq(N)[None, :] / TEXEL_MM


def band(size_mm, sx=1.0, sy=1.0, width=0.7, angle=0.0):
    """Zero-mean, unit-variance periodic noise with features of about size_mm.
    sx / sy stretch the features along x / y (anisotropic grain), rotated by angle (radians)."""
    c, s_ = np.cos(angle), np.sin(angle)
    ux = fx * c + fy * s_
    uy = -fx * s_ + fy * c
    f = np.sqrt((ux * sx) ** 2 + (uy * sy) ** 2)
    f0 = 1.0 / size_mm
    amp = np.exp(-0.5 * (np.log(np.maximum(f, 1e-6) / f0) / width) ** 2)
    amp[0, 0] = 0.0
    spec = np.fft.fft2(rng.standard_normal((N, N))) * amp
    out = np.real(np.fft.ifft2(spec))
    return out / (out.std() + 1e-9)


def norm01(a):
    lo, hi = np.percentile(a, 0.5), np.percentile(a, 99.5)
    return np.clip((a - lo) / (hi - lo + 1e-9), 0.0, 1.0)


def pack(name, h_mm, cavity, rough):
    """h_mm: height in millimetres. Normal from periodic central differences."""
    dx = (np.roll(h_mm, -1, 1) - np.roll(h_mm, 1, 1)) / (2.0 * TEXEL_MM)
    dy = (np.roll(h_mm, -1, 0) - np.roll(h_mm, 1, 0)) / (2.0 * TEXEL_MM)
    n = np.dstack([-dx, dy, np.ones_like(dx)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    # every map darkens by the same average, so swapping kinds never shifts a material's colour
    cavity = 1.0 - (1.0 - cavity) * (0.07 / max(float((1.0 - cavity).mean()), 1e-4))
    rgba = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, np.clip(cavity, 0, 1), np.clip(rough, 0, 1)])
    Image.fromarray((rgba * 255.0 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, name + ".png"))
    print(name, "slope rms %.2f" % float(np.sqrt((dx ** 2 + dy ** 2).mean())), "cavity mean %.3f" % float(cavity.mean()))


def stone():
    # concrete, asphalt binder, brick, plaster, stone: sand grains, fine pits, a few deeper pores
    grains = band(0.9) * 0.6 + band(0.45) * 0.35 + band(2.5) * 0.5
    pits = np.clip(-band(0.8) - 2.0, 0.0, None)       # sparse pores ~0.5-1 mm
    h = grains * 0.035 - pits * 0.12 + band(6.0) * 0.06
    cav = 1.0 - 0.25 * norm01(-h) ** 1.5 - 0.25 * np.clip(pits * 2.0, 0, 1)
    rough = 0.95 + 0.05 * band(1.2) * 0.5
    pack("stone", h, cav, rough)


def wood():
    # fibres along y (texture v): long thin grain lines, early/late wood bands, open pores
    fibres = band(0.35, sx=1.0, sy=0.04)
    bands = band(2.2, sx=1.0, sy=0.03, width=0.45)
    pores = np.clip(-band(0.35, sx=1.0, sy=0.12) - 2.2, 0.0, None)
    h = fibres * 0.022 + bands * 0.035 - pores * 0.09
    cav = 1.0 - 0.12 * norm01(bands) - 0.08 * norm01(-fibres) - 0.35 * np.clip(pores * 2.5, 0, 1)
    rough = 0.92 + 0.06 * norm01(-bands) + 0.1 * np.clip(pores * 2.0, 0, 1)
    pack("wood", h, cav, np.minimum(rough, 1.0))


def fabric():
    # plain weave, ~1 mm thread pitch: warp along y, weft along x, over/under alternating.
    # Each yarn is slubbed (thicker / brighter in places along its length) and the threads wander,
    # so the grid never reads as perfectly regular lines.
    pitch_px = 5                      # 5 texels ~ 1 mm
    y, x = np.mgrid[0:N, 0:N].astype(np.float64)
    pitch_px = N / round(N / pitch_px)    # whole number of threads per tile: seamless
    u = (x + band(4.0) * 0.8) / pitch_px
    v = (y + band(4.0) * 0.8) / pitch_px
    slub_warp = 1.0 + 0.35 * band(3.0, sx=1.0, sy=0.15)   # varies along the warp (y)
    slub_weft = 1.0 + 0.35 * band(3.0, sx=0.15, sy=1.0)   # varies along the weft (x)
    warp = np.cos(np.pi * (u % 1.0 - 0.5)) ** 0.8 * slub_warp
    weft = np.cos(np.pi * (v % 1.0 - 0.5)) ** 0.8 * slub_weft
    over = ((np.floor(u) + np.floor(v)) % 2.0)
    h = np.where(over > 0.5, warp * (0.65 + 0.35 * weft), weft * (0.65 + 0.35 * warp)) * 0.06
    fuzz = band(0.25) * 0.008 + band(1.2) * 0.012
    h = h + fuzz
    cav = 0.75 + 0.25 * norm01(h) * (0.85 + 0.15 * norm01(band(2.0)))
    rough = np.full_like(h, 1.0)
    pack("fabric", h, cav, rough)


def metal():
    # brushed finish: very long thin streaks along x plus a few fine scratches
    streaks = band(0.12, sx=0.01, sy=1.0, width=1.0)
    scratches = np.clip(band(0.15, sx=0.004, sy=1.0) - 2.6, 0.0, None)
    h = streaks * 0.02 - scratches * 0.03
    cav = 1.0 - 0.05 * norm01(-streaks) - 0.15 * np.clip(scratches * 3, 0, 1)
    rough = 0.9 + 0.1 * norm01(streaks)
    pack("metal", h, cav, rough)


def plastic():
    # moulded plastic, laminate and paint: soft orange peel and a faint matte grain
    peel = band(1.8, width=0.6)
    grain = band(0.3)
    h = peel * 0.03 + grain * 0.004
    cav = 1.0 - 0.06 * norm01(-peel)
    rough = 0.94 + 0.06 * norm01(grain)
    pack("plastic", h, cav, rough)


def leather():
    # pebbled grain: rounded cells ~1.5 mm with creased borders, plus fine wrinkles
    cells = np.abs(band(1.4, width=0.4))
    creases = np.exp(-(cells / 0.45) ** 2)
    h = cells * 0.03 - creases * 0.03 + band(0.3) * 0.004
    cav = 1.0 - 0.3 * creases
    rough = 0.9 + 0.1 * creases
    pack("leather", h, cav, rough)


def skin():
    # human skin: fine pores (0.1-0.3 mm, sparse) and the criss-cross of skin lines (~1 mm cells)
    lines_a = band(0.25, sx=0.15, sy=1.0, angle=0.7)
    lines_b = band(0.25, sx=0.15, sy=1.0, angle=-0.75)
    furrows = -np.abs(lines_a) * 0.6 - np.abs(lines_b) * 0.6
    pores = np.clip(-band(0.22) - 2.3, 0.0, None)
    h = furrows * 0.026 - pores * 0.08 + band(1.5) * 0.02
    cav = 1.0 - 0.12 * norm01(-furrows) - 0.5 * np.clip(pores * 2.0, 0, 1)
    rough = 0.92 + 0.08 * norm01(-furrows) + 0.1 * np.clip(pores, 0, 1)
    pack("skin", h, cav, np.minimum(rough, 1.0))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for fn in (stone, wood, fabric, metal, plastic, leather, skin):
        fn()
