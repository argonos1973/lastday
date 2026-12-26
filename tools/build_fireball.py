"""Pre-integrate a turbulent fuel burst for the Compatibility renderer.

Requires numpy (also supplied with Blender) and ffmpeg. No images or
recordings are used. Frames run left to right, from ignition to cold soot.
"""
from pathlib import Path
from subprocess import run

import numpy as np

OUT = Path(__file__).resolve().parents[1] / "assets/textures/fuel_burst.png"
SIDE = 224
ROWS, COLS = 6, 8
SEED = np.random.default_rng(1031)
FIELD = SEED.standard_normal((48, 48, 48), dtype=np.float32)


def noise(z, y, x, frequency, t):
    """Trilinear value noise on three independent sample axes."""
    v = FIELD
    for axis, coord in enumerate((z, y, x)):
        p = coord.ravel()*frequency + (t, -1.75*t, .65*t)[axis]
        i = np.floor(p).astype(np.int32)
        w = (p-i).astype(np.float32)
        w = (w*w*(3-2*w)).reshape([-1 if n == axis else 1 for n in range(3)])
        a = np.take(v, i % 48, axis)
        v = a + w*(np.take(v, (i+1) % 48, axis)-a)
    return v


def frame(t):
    expansion = .18 + .69*(1-np.exp(-t*11)) + .13*t
    line = np.linspace(-1, 1, SIDE, dtype=np.float32)/expansion
    z = np.linspace(-.75, .75, 32, dtype=np.float32)[:, None, None]
    y = -line[None, :, None]
    x = line[None, None, :]
    # Hot lobes shear apart as they rise. Turbulence travels with the
    # expanding volume, not the camera or the edges of the texture.
    cloud = .45 - np.sqrt(x*x + y*y + z*z)
    rng = np.random.default_rng(57)
    for i in range(14):
        angle = i*2.4
        a = np.cos(angle)*rng.uniform(.28, .5)
        b = np.sin(angle)*rng.uniform(.18, .45)
        c = rng.uniform(-.34, .34)
        r = rng.uniform(.18, .35)
        drift = (b+.45)*t*.22
        lobe = r - np.sqrt((x-a*(1+.26*t))**2 + (y-b-drift)**2 + (z-c)**2)
        cloud = np.maximum(cloud, lobe)
    n = noise(z, y, x, 4, t*1.6)
    detail = sum(noise(z, y, x, 8*2**i, t*(2+i))*2**(-.68*i) for i in range(5))
    d = (cloud + .095*n + .068*detail) * 8
    density = np.clip(d+.28, 0, 1)*(.78-.54*t**2)
    heat = np.clip(1.27 - 2.38*t - .24*y + .18*n - .21*detail + .19*np.minimum(d, 0), 0, 1)
    # Smoke receives skylight from above and warm light from the core.
    sky = np.exp(-np.cumsum(density, axis=1)*.14*expansion)
    soot = (.095 + .29*sky) * np.clip(1+.14*detail, .3, 1.4)
    trans = np.cumprod(1-density, axis=0)
    weights = density*np.concatenate([np.ones_like(z[:1]+x+y), trans[:-1]])
    opacity = 1-trans[-1]
    rgba = np.empty((SIDE, SIDE, 4), dtype=np.float32)
    for ch, peak in enumerate((2.05, .99, .59)):
        color = soot*(1-.075*ch) + peak*heat**(1.6+ch*2.5)
        rgba[:, :, ch] = np.sum(weights*color, axis=0)/np.maximum(.001, opacity)
    edge = np.clip((.99-np.maximum(abs(x), abs(y))*expansion)*12, 0, 1)
    rgba[:, :, 3] = opacity*edge*np.clip((1-t)*3.4, 0, 1)
    return np.rint(np.clip(rgba*255, 0, 255)).astype(np.uint8)


def bake():
    sheet = np.empty((ROWS*SIDE, COLS*SIDE, 4), dtype=np.uint8)
    for i in range(ROWS*COLS):
        r, c = divmod(i, COLS)
        sheet[r*SIDE:(r+1)*SIDE, c*SIDE:(c+1)*SIDE] = frame(i/(ROWS*COLS-1))
    run(["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba",
         "-s", f"{COLS*SIDE}x{ROWS*SIDE}", "-i", "-", "-frames:v", "1", str(OUT)],
        input=sheet.tobytes(), check=True)


if __name__ == "__main__":
    bake()
