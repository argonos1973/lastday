"""Pack model tables and CC0 asset links for the offline credits, without loading art."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "THIRD_PARTY_ASSETS.md"
OUTPUT = ROOT / "assets/models/credits.tres"


def pack():
    works = {}
    document = SOURCE.read_text(encoding="utf-8")
    for row in document.splitlines():
        if not row.startswith("| [") or "](https://sketchfab.com/3d-models/" not in row:
            continue
        model, author, _ = row[2:].split(" | ", 2)
        title, url = model[1:-1].rsplit("](", 1)
        author = re.sub(r"^\[(.*?)\]\(.*\)$", r"\1", author)
        works[url] = f"[b]{title} · {author}[/b]\n{url}"
    if not works:
        raise ValueError("No model credits found")
    linked = set(re.findall(r"\]\((https://sketchfab\.com/3d-models/[^)]+)\)", document))
    missing = linked - works.keys()
    if missing:
        raise ValueError(f"Add model and author table rows for: {sorted(missing)}")
    text = "\n\n".join(works.values())
    public_domain = []
    for name, domain in (("Poly Haven", "polyhaven.com"), ("ambientCG", "ambientcg.com")):
        pattern = rf"\[([^\]]+)\]\((https://{re.escape(domain)}/(?:a/|view\?id=)[^)]+)\)"
        assets = {url: title for title, url in re.findall(pattern, document)}
        if assets:
            public_domain.append(f"[b]{name} · CC0[/b]   https://{domain}/license\n"
                                 + ", ".join(sorted(assets.values(), key=str.casefold)))
    cc0 = "\n\n".join(public_domain)
    OUTPUT.write_text('[gd_resource type="Resource" format=3]\n\n[resource]\n'
                      f'metadata/text = {json.dumps(text, ensure_ascii=False)}\n'
                      f'metadata/cc0 = {json.dumps(cc0, ensure_ascii=False)}\n', encoding="utf-8")
    print(f"{len(works)} model credits -> {OUTPUT}")


if __name__ == "__main__":
    pack()
