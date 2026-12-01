"""Build the local preview gallery after EastCoastPreview and RifleAimPreview."""
import html
import math
import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "outputs/coast"
SHOTS = [
    ("Comisaría marítima", "preview-comisaria.png"),
    ("Recepción y mobiliario", "preview-recepcion.png"),
    ("Escalera interior", "preview-escaleras.png"),
    ("Segunda planta", "preview-segunda-planta.png"),
    ("Acceso a la azotea", "preview-azotea.png"),
    ("Armería y cartuchos", "preview-inventario.png"),
    ("Puerto y amarre", "preview-muelle.png"),
    ("Costa completa · 1,4 km", "preview-costa-completa.png"),
    ("Playa del norte", "preview-playa-norte.png"),
    ("Cayo de Pinos y Bajo de Sal", "preview-islas-aerea.png"),
    ("Base militar", "preview-base-militar.png"),
    ("Campamento insular", "preview-campamento.png"),
    ("Botín de tienda", "preview-tienda-botin.png"),
    ("Fusil militar", "preview-rifle-militar.png"),
    ("Botín de playa", "preview-botin-playa.png"),
    ("Lancha y postura de remo", "preview-bote-remando.png"),
    ("Peces costeros", "preview-peces-norte.png"),
    ("Escopeta · equipada", "shotgun_idle_three_quarter_idle.png"),
    ("Escopeta · apuntado", "shotgun_aim_side.png"),
    ("Escopeta · agachado", "shotgun_idle_crouch_idle_50_three_quarter_idle.png"),
    ("Escopeta · cuerpo a tierra", "shotgun_idle_prone_idle_50_side_idle.png"),
    ("Escopeta · disparo", "shotgun_aim_fire_side.png"),
    ("Escopeta · recarga", "shotgun_idle_reload_stand_50_three_quarter_idle.png"),
    ("Monitor · costa ampliada", "preview-monitor-es.png"),
    ("Comisaría dentro del mundo", "east-fachada.png"),
    ("Playa norte dentro del mundo", "east-norte.png"),
]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for _, name in SHOTS:
        source = ROOT / "build/tmp" / name
        if source.exists() and not name.startswith("preview-"):
            shutil.copy2(source, OUT / name)
        if not (OUT / name).is_file():
            raise FileNotFoundError(OUT / name)
    font_path = Path("/System/Library/Fonts/Supplemental/Arial.ttf")
    font = ImageFont.truetype(str(font_path), 18) if font_path.exists() else ImageFont.load_default()
    heading = ImageFont.truetype(str(font_path), 30) if font_path.exists() else font
    width, height = 352, 232
    sheet = Image.new("RGB", (width * 4, 82 + height * math.ceil(len(SHOTS) / 4)), "#13202a")
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 18), "DISTRITO DE MAREAS · VISTA PREVIA LOCAL", fill="#e9efe9", font=heading)
    cards = []
    for i, (title, name) in enumerate(SHOTS):
        image = Image.open(OUT / name).convert("RGB")
        thumb = ImageOps.contain(image, (width - 16, 184))
        x, y = (i % 4) * width + 8, 82 + (i // 4) * height
        sheet.paste(thumb, (x + (width - 16 - thumb.width) // 2, y + (184 - thumb.height) // 2))
        draw.text((x + 2, y + 190), title, font=font, fill="#e9efe9")
        cards.append(f'<figure><a href="{name}"><img loading="lazy" src="{name}" alt="{html.escape(title)}"></a>'
                     f'<figcaption>{html.escape(title)}</figcaption></figure>')
    sheet.save(OUT / "preview-contact-sheet.png")
    page = """<!doctype html><html lang="es"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Distrito de Mareas · Previews</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#101b23;color:#e9efe9;font:16px system-ui,sans-serif}
header,main,footer{max-width:1440px;margin:auto;padding:28px}header{padding-top:46px}
small{letter-spacing:.2em;text-transform:uppercase;color:#93b9bf}h1{font-size:clamp(30px,5vw,56px);margin:8px 0}
p{color:#b6c6cc;line-height:1.7}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:20px}
figure{margin:0;background:#1a2a35;border:1px solid #334954;border-radius:10px;overflow:hidden}
img{display:block;width:100%;aspect-ratio:16/9;object-fit:contain;background:#0b141a}
a{color:#add5d8}figcaption{padding:14px 16px}dialog{padding:8px;background:#14232d;color:white;border:0;max-width:96vw}
dialog::backdrop{background:#000d}dialog img{max-width:90vw;max-height:82vh;aspect-ratio:auto;width:auto;margin:auto}
button{float:right;background:#294854;color:white;border:0;border-radius:4px;padding:8px 16px;cursor:pointer}
</style><header><small>Last Day · Versión local</small><h1>Distrito de Mareas</h1>
<p>Dos plantas y azotea, nuevo mobiliario y puerto, costa ampliada y escopeta funcional.
Abre cada imagen para verla a tamaño completo.</p><a href="preview-contact-sheet.png">Ver la hoja de contacto</a></header>
<main>""" + "\n".join(cards) + """</main><footer><p>Capturas en Godot y monitor local.
Las vistas de detalle muestran los recursos del juego en escenas sin HUD; las dos últimas muestran el mundo completo.</p></footer>
<dialog><button aria-label="Cerrar">Cerrar ✕</button><img alt=""><p></p></dialog>
<script>const d=document.querySelector('dialog');document.querySelectorAll('figure a').forEach(a=>a.onclick=e=>{
e.preventDefault();d.querySelector('img').src=a.href;d.querySelector('img').alt=a.querySelector('img').alt;
d.querySelector('p').textContent=a.querySelector('img').alt;d.showModal();});
d.querySelector('button').onclick=()=>d.close();d.onclick=e=>{if(e.target===d)d.close();};</script></html>"""
    (OUT / "index.html").write_text(page, encoding="utf-8")
    print(f"Gallery: {len(SHOTS)} previews -> {OUT / 'index.html'}")


if __name__ == "__main__":
    main()
