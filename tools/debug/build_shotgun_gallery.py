"""Package rendered ShotgunPresentationPreview/GroundPickupPreview captures."""
import argparse
from html import escape
from pathlib import Path
from shutil import copy2
import subprocess

from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageOps

parser = argparse.ArgumentParser()
for name in ("captures", "before", "pickup", "out"):
    parser.add_argument("--" + name, type=Path, required=True)
args = parser.parse_args()
args.out.mkdir(parents=True, exist_ok=True)
for folder in ("vistas", "anterior"):
    (args.out / folder).mkdir(exist_ok=True)
for image in args.captures.glob("*.png"):
    copy2(image, args.out / "vistas" / image.name)

comparisons = [
    ("cuerpo-entero", "Proporción"),
    ("apuntando-mano-derecha", "Mano derecha"),
    ("apuntando-mano-izquierda", "Mano izquierda"),
    ("vista-jugador", "Vista del jugador"),
]
for key, _ in comparisons:
    copy2(args.before / (key + ".png"), args.out / "anterior" / (key + ".png"))
pickup = [(22, "Alcanzar"), (50, "Agarrar"), (72, "Incorporarse"), (114, "Equipada")]
for frame, _ in pickup:
    copy2(args.pickup / f"{frame:03d}.png", args.out / "vistas" / f"recogida-{frame}.png")

for source, fps, name in [
    (args.captures / "movimiento" / "motion_%04d.png", 30, "movimiento.mp4"),
    (args.pickup / "%03d.png", 60, "recogida.mp4"),
]:
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", str(fps), "-i", str(source),
                    "-c:v", "libx264", "-preset", "fast", "-crf", "20", "-pix_fmt", "yuv420p",
                    "-movflags", "+faststart", str(args.out / name)], check=True)

poses = [
    ("objeto", "Modelo"), ("cuerpo-entero", "Equipada"),
    ("equipada-cuerpo-perfil", "Proporción de perfil"), ("apuntando-cuerpo-perfil", "Apuntando de perfil"),
    ("walk_forward", "Caminar"), ("run_forward", "Correr"),
    ("crouch_idle", "Agachado"), ("prone_idle", "Tumbado"),
    ("gesto-disparo", "Gesto de disparo"), ("corredera", "Corredera"),
    ("recarga", "Recarga"), ("espalda", "En la espalda"),
    ("inventario", "Inventario"), ("con-guantes", "Con guantes"),
]
angles = [
    ("frente", "Frente"), ("perfil", "Perfil derecho"), ("reverso", "Perfil izquierdo"),
    ("tres-cuartos", "Tres cuartos"), ("desde-arriba", "Desde arriba"),
    ("hombro", "Desde atrás"), ("mano-derecha", "Mano derecha"), ("mano-izquierda", "Mano izquierda"),
]

def assets(entries):
    return [(f"vistas/{key}.png", title) for key, title in entries]

def figures(entries):
    return "".join(
        f'<figure><a href="{file}"><img loading="lazy" src="{file}" alt="{escape(title)}"></a>'
        f'<figcaption>{escape(title)}</figcaption></figure>' for file, title in entries)

def sheet(name, title, entries, columns):
    width, margin, gap = 1536, 24, 18
    cell = (width - margin * 2 - gap * (columns - 1)) // columns
    height = cell * 9 // 16
    rows = (len(entries) + columns - 1) // columns
    board = Image.new("RGB", (width, 100 + rows * (height + 45)), "#eee9dc")
    draw = ImageDraw.Draw(board)
    fonts = Path("/System/Library/Fonts/Supplemental")
    heading = ImageFont.truetype(str(fonts / "Georgia.ttf"), 38)
    text = ImageFont.truetype(str(fonts / "Trebuchet MS.ttf"), 20)
    draw.text((margin, 25), title, fill="#182723", font=heading)
    for i, (file, label) in enumerate(entries):
        x, y = margin + i % columns * (cell + gap), 95 + i // columns * (height + 45)
        with Image.open(args.out / file) as original:
            image = ImageOps.contain(original.convert("RGB"), (cell, height))
        draw.rectangle((x, y, x + cell, y + height), fill="#526367")
        board.paste(image, (x + (cell - image.width) // 2, y + (height - image.height) // 2))
        draw.text((x, y + height + 7), label, fill="#182723", font=text)
    board.save(args.out / name, quality=94)

pairs = [(f"{folder}/{key}.png", f"{title} · {label}")
         for key, title in comparisons
         for folder, label in [("anterior", "entrega anterior"), ("vistas", "revisión actual")]]
sheet("comparativa.jpg", "Escopeta · revisión de proporción, manos y mira", pairs, 2)
sheet("posturas.jpg", "Escopeta · movimiento y equipo", assets(poses), 3)
controls = assets([("vista-jugador", "Escopeta"), ("control-m4", "M4"), ("control-telescopica", "Francotirador")])
html = """<!doctype html><html lang="es"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Last Day · Escopeta · Revisión 2</title><style>
*{box-sizing:border-box}html{scroll-behavior:smooth}body{margin:0;background:#eee9dc;color:#182723;font:17px/1.5 system-ui,sans-serif}
main{max-width:1450px;margin:auto;padding:28px clamp(16px,4vw,54px)}h1,h2{font-family:Georgia,serif;font-weight:400;line-height:1.15}
h1{font-size:clamp(36px,6vw,76px);margin:14px 0}h2{font-size:34px}small{letter-spacing:.12em;color:#935f2d;font-weight:bold}
a{color:inherit;text-underline-offset:4px}nav{display:flex;flex-wrap:wrap;gap:12px 24px;padding:18px 0;border-block:1px solid #bbb9a8}
p{max-width:75ch;color:#4d5c54}.grid,.pairs{display:grid;gap:18px;grid-template-columns:repeat(auto-fit,minmax(min(280px,100%),1fr))}
.pairs{grid-template-columns:1fr 1fr}figure{margin:0;min-width:0}img{width:100%;aspect-ratio:16/9;object-fit:contain;display:block;background:#526367}
figcaption{font-size:15px;padding:7px 0 18px}section{padding:25px 0;border-bottom:1px solid #bbb9a8}video{width:100%;max-width:1000px;background:#182723}
.links{display:flex;gap:20px;flex-wrap:wrap;margin:20px 0}footer{padding:28px 0;color:#4d5c54}
@media(max-width:600px){.pairs{gap:7px}figcaption{font-size:12px}h2{font-size:28px}}
</style><main><small>LAST DAY / REVISIÓN VISUAL 02</small><h1>Escopeta de corredera</h1>
<p>Nueva revisión de la escala, el agarre y el punto delantero. Capturas directas de Godot.
Pulsa cualquier imagen para verla a tamaño completo.</p>
<div class="links"><a href="comparativa.jpg">Lámina comparativa</a><a href="posturas.jpg">Lámina de posturas</a>
<a href="movimiento.mp4">Vídeo de movimiento</a><a href="recogida.mp4">Vídeo de recogida</a></div>
<nav><a href="#comparar">Comparación</a><a href="#movimiento">Movimiento</a><a href="#recogida">Recogida</a>
<a href="#vistas">Todas las vistas</a><a href="#miras">Miras</a></nav>"""
html += '<section id="comparar"><h2>Anterior / actual</h2><div class="pairs">' + figures(pairs) + '</div></section>'
html += '<section id="movimiento"><h2>Movimiento y agarre</h2><video controls playsinline preload="metadata" src="movimiento.mp4" poster="vistas/apuntando-perfil.png"></video></section>'
html += '<section id="recogida"><h2>Del suelo a las manos</h2><video controls playsinline preload="metadata" src="recogida.mp4" poster="vistas/recogida-50.png"></video><div class="grid">'
html += figures([(f"vistas/recogida-{n}.png", title) for n, title in pickup]) + '</div></section>'
html += '<section id="vistas"><h2>Posturas y equipo</h2><div class="grid">' + figures(assets(poses)) + '</div></section>'
for prefix, title in [("equipada", "Equipada"), ("apuntando", "Apuntando")]:
    html += f'<section><h2>{title} · ocho ángulos</h2><div class="grid">'
    html += figures(assets([(prefix + "-" + key, text) for key, text in angles])) + '</div></section>'
html += '<section id="miras"><h2>Vistas del jugador</h2><div class="grid">' + figures(controls) + '</div></section>'
html += '<footer>Godot 4.7 · Revisión local de Last Day</footer></main></html>'
(args.out / "index.html").write_text(html, encoding="utf-8")
for key in ("control-m4", "control-telescopica"):
    with Image.open(args.before / (key + ".png")) as before, Image.open(args.captures / (key + ".png")) as current:
        print(key, "identical" if not ImageChops.difference(before.convert("RGB"), current.convert("RGB")).getbbox() else "changed")
print("GALLERY", args.out, "captures", len(list((args.out / "vistas").glob("*.png"))))
