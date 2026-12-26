"""Pack just the production meshes from the Blender study. Pillow, no external URI at runtime."""
import copy
import argparse
import io
import json
import shutil
import struct
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "tools/prototypes/coast/assets"
DST = ROOT / "assets/models/environment/east_coast"
TARGETS = set()


def pack(source, target, select=None, collision=False, prefixes=()):
    if TARGETS and target not in TARGETS:
        return
    data = (SRC / (source + ".glb")).read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    old = json.loads(data[20:20+size])
    raw = data[28+size:]
    doc = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": []}]}
    binary = bytearray()
    cache = {}

    def store(key, val):
        dest = doc.setdefault(key, [])
        dest.append(val)
        return len(dest)-1

    def payload(v):
        view = old["bufferViews"][v]
        start = view.get("byteOffset", 0)
        return raw[start:start+view["byteLength"]]

    def view(content, stride=None):
        binary.extend(b"\0" * (-len(binary) % 4))
        result = {"buffer": 0, "byteOffset": len(binary), "byteLength": len(content)}
        if stride:
            result["byteStride"] = stride
        binary.extend(content)
        return store("bufferViews", result)

    def colour(i):
        # Blend weights and dressing tints need 8 bits, not 12-16 bytes of
        # float per vertex: the beach alone carries ~100k coloured vertices.
        if ("colour", i) in cache:
            return cache["colour", i]
        d = old["accessors"][i]
        if d["componentType"] != 5126:
            return use("accessors", i)
        n = 3 if d["type"] == "VEC3" else 4
        src = payload(d["bufferView"])
        stride = old["bufferViews"][d["bufferView"]].get("byteStride", 4*n)
        start = d.get("byteOffset", 0)
        out = bytearray()
        for k in range(d["count"]):
            vals = struct.unpack_from("<%df" % n, src, start+k*stride)
            out += bytes(max(0, min(255, round(c*255))) for c in vals)
            if n == 3:
                out.append(255)
        j = store("accessors", {"bufferView": view(bytes(out)), "componentType": 5121, "normalized": True,
                                "count": d["count"], "type": "VEC4"})
        cache["colour", i] = j
        return j

    def use(key, i):
        if (key, i) in cache:
            return cache[key, i]
        d = copy.deepcopy(old[key][i])
        if key == "nodes":
            if "children" in d:
                d["children"] = [use("nodes", j) for j in d["children"]]
            if "mesh" in d:
                d["mesh"] = use("meshes", d["mesh"])
            d["name"] = d["name"].removesuffix("-colonly").removesuffix("-col") + ("-colonly" if collision else "")
        elif key == "meshes":
            for p in d["primitives"]:
                if collision:
                    p["attributes"] = {"POSITION": p["attributes"]["POSITION"]}
                    p.pop("material", None)
                elif "material" in p:
                    p["material"] = use("materials", p["material"])
                p["attributes"] = {a: (colour(j) if a == "COLOR_0" else use("accessors", j))
                                   for a,j in p["attributes"].items()}
                p["indices"] = use("accessors", p["indices"])
        elif key == "accessors":
            d["bufferView"] = use("bufferViews", d["bufferView"])
        elif key == "bufferViews":
            j = view(payload(i), d.get("byteStride"))
            cache[key,i] = j
            return j
        elif key == "images":
            img = Image.open(io.BytesIO(payload(d["bufferView"]))).convert("RGB")
            out = io.BytesIO()
            img.save(out, format="WEBP", quality=92, method=6,
                     lossless=source=="exhibit" and not d["name"].endswith("_color"))
            # Blender can export several baked tints with the source image's name.
            name = d["name"]
            if any(other["name"] == name for other in old["images"][:i]):
                name = f"{source}_{name}_{i}"
            # The island depot has its own baked tints of the station scans.
            # Do not overwrite the station's textures when packing this asset.
            filename=("cay_" if target=="cay" else "")+name+".webp"
            (DST/filename).write_bytes(out.getvalue())
            d={"name":d["name"],"uri":filename,"mimeType":"image/webp"}
        elif key == "textures":
            d["extensions"] = {"EXT_texture_webp":{"source":use("images",d.pop("source"))}}
            d["sampler"] = use("samplers",d["sampler"])
            doc["extensionsUsed"] = doc["extensionsRequired"] = ["EXT_texture_webp"]
        elif key == "materials":
            if d.get("name") == "Suelo insular":
                # Runtime uses the same source scans as the mainland. Do not
                # distribute the fallback glTF texture a second time.
                d={"name":"Suelo insular"}
            for props in [d, d.get("pbrMetallicRoughness", {})]:
                for k,t in props.items():
                    if k.endswith("Texture"):
                        t["index"] = use("textures",t["index"])
        j = store(key, d)
        cache[key,i] = j
        return j

    for i in old["scenes"][old["scene"]]["nodes"]:
        name = old["nodes"][i]["name"]
        if select is None or name in select or name.startswith(prefixes):
            doc["scenes"][0]["nodes"].append(use("nodes",i))
    assert doc["scenes"][0]["nodes"]
    doc["buffers"] = [{"byteLength":len(binary)}]
    txt=json.dumps(doc,separators=(",",":")).encode()
    txt+=b" "*(-len(txt)%4)
    binary.extend(b"\0"*(-len(binary)%4))
    result=struct.pack("<4sIIII",b"glTF",2,28+len(txt)+len(binary),len(txt),0x4e4f534a)+txt
    # The estuary has its own Godot import settings. Distinct source paths
    # also invalidate pre-river caches when an existing checkout is updated.
    filename = "estuary_" + target if target in {"mainland", "mainland_physics", "sea"} else target
    (DST/(filename+".glb")).write_bytes(result+struct.pack("<II",len(binary),0x004e4942)+binary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assets", help="Comma-separated production asset names; default: all")
    args = parser.parse_args()
    TARGETS = set(args.assets.split(",")) if args.assets else set()
    DST.mkdir(exist_ok=True)
    pack("station","station",{"StationShell-col","StationFacing","InteriorStation"})
    pack("station","station_physics",{"StationShell-col","InteriorSolid-colonly",
                                     "StairRamp_0-colonly","StairRamp_1-colonly"},True)
    for name, nodes in [("pier",{"MuelleEste"}),("cay",{"Cayo de Pinos-col","Cayo de PinosDetails","Deposito-col","DepositoAcabados"}),
                        ("salt_island",{"Bajo de Sal-col","Bajo de SalDetails"}),
                        ("north_island",{"Isla Norte-col","Isla NorteDetails"}),
                        ("lighthouse_island",{"Isla del Faro-col","Isla del FaroDetails"}),
                        ("needle_island",{"Isla de la Aguja-col","Isla de la AgujaDetails"}),
                        ("heath_island",{"Isla del Brezo-col","Isla del BrezoDetails"}),
                        ("alder_island",{"Isla de los Alisos-col","Isla de los AlisosDetails"}),
                        ("watch_island",{"Isla del Vigia-col","Isla del VigiaDetails"}),
                        ("reed_island",{"Isla del Junco-col","Isla del JuncoDetails"}),
                        ("arch_island",{"Isla del Arco-col","Isla del ArcoDetails"}),
                        ("horizon_island",{"Isla del Horizonte-col","Isla del HorizonteDetails"})]:
        pack("littoral",name,nodes)
        pack("littoral",name+"_physics",{"MuelleEsteBase-colonly"} if name=="pier" else
             {n for n in nodes if n.endswith("-col")} | ({"DepositoMuebles-colonly"} if name=="cay" else set()),True)
    pack("exhibit","exhibit")
    pack("launch","launch")
    pack("shell_box","shell_box")
    pack("door","door")
    pack("coast_mainland","mainland",{"PlayaContinentalDetails","FondoMarino"},
         prefixes=("PlayaTramo_", "PlayaDressing_"))
    pack("coast_mainland","mainland_physics",{"PlayaContinental-col"},True)
    pack("coast_mainland","sea",{"MarCostero","HorizonteMarino"})
    pack("coast_mainland","helipad",{"Helipuerto"})
    # A mainland-only rebuild leaves the island data and pilot project intact.
    if TARGETS and TARGETS <= {"mainland", "mainland_physics", "sea"}:
        raise SystemExit(0)
    # A Resource dependency is included automatically in every Godot export;
    # a JSON opened by FileAccess alone would be absent from the final PCK.
    (DST/"islands.tres").write_text('[gd_resource type="Resource" format=3]\n\n[resource]\nmetadata/json = '+
                                   json.dumps((SRC/"islands.json").read_text())+'\n')
    if TARGETS:
        raise SystemExit(0)
    # The pilot runs the same water/fish code. Copy verbatim instead of keeping
    # a simplified shader or a separate, drifting simulation implementation.
    preview=SRC.parent
    dependencies=[
        "scripts/CoastLandscape.gd","scripts/RiverWater.gd","scripts/CombatProf.gd",
        "scripts/SeaSwell.gd","scripts/SeaWind.gd","scripts/RiverMouth.gd","scripts/BoatWaterMask.gd",
        "scripts/FishController.gd","scripts/SimpleObjLoader.gd",
        "shaders/fish_skin.gdshader","shaders/coast_ground.gdshader",
        "assets/models/environment/east_coast/islands.tres",
        "assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg",
        "assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg.import",
        "assets/textures/dirt_road/Ground038_1K-JPG_NormalGL.jpg",
        "assets/textures/dirt_road/Ground038_1K-JPG_NormalGL.jpg.import",
    ]
    for texture in (
        "aerial_beach_01/textures/aerial_beach_01_diff_2k.jpg",
        "aerial_beach_01/textures/aerial_beach_01_nor_gl_2k.jpg",
        "forest_leaves_02/textures/forest_leaves_02_nor_gl_2k.jpg",
    ):
        dependencies += ["assets/external/polyhaven/"+texture+ext for ext in ("",".import")]
    dependencies += ["assets/external/quaternius_fish_obj/OBJ/Fish%d.%s"%(i,ext)
                     for i in (1,2,3) for ext in ("obj","mtl")]
    for name in dependencies:
        target=preview/name
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(ROOT/name,target)
