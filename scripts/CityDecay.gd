extends Node3D
## Deterministic dressing outside the clear walking/door/stair routes.
## Only the ground cover lives here. Courtyard birches are real forest entries
## on both peers, not scenery colliders attached to a client-only scene.
const Plants = preload("res://scripts/ForestUnderstory.gd")
const Streets = preload("res://scripts/CityStreetscape.gd")

func _ready() -> void:
 var rng := RandomNumberGenerator.new()
 rng.seed = 812
 var material := Plants.grass_material()
 var queues: Array = []
 for v in Plants.GRASSES.size(): queues.append([])
 var placed := 0
 while placed < 1500:
  var x: float
  var z: float
  if placed % 5 == 0: # fringe along the edges of both streets
   x = rng.randf_range(-34,34)
   z = rng.randf_range(7.2,10.8) * (-1 if placed % 2 else 1)
   if placed % 10 == 0: var t := x; x = z; z = t
  else: # yards: off the streets, outside the building footprints
   x = rng.randf_range(-40,40) * (1 if placed % 2 else -1)
   z = rng.randf_range(-30,30)
   if absf(x) < 6.6 or absf(z) < 6.6: continue
  if Streets.on_pavement(Streets.ORIGIN + Vector3(x,0,z), .45): continue
  if absf(absf(x)-16) < 6.5 and absf(absf(z)-17) < 6.5: continue
  if absf(absf(x)-16) < 1.6 and absf(z) < 12: continue
  var h := rng.randf_range(.30,.72)
  var r := rng.randf_range(.20,.42)
  var c := Color(.15,.30,.10).lerp(Color(.32,.42,.14),rng.randf()).darkened(rng.randf_range(0.0,.12))
  var variant := rng.randi() % queues.size()
  var basis := Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3(r,h,r))
  (queues[variant] as Array).append(Transform3D(basis,Vector3(x,.008,z)))
  (queues[variant] as Array).append(MaterialFactory.grass_pigment(c))
  placed += 1
 for v in queues.size():
  var entries: Array = queues[v]
  var mm := MultiMesh.new()
  mm.transform_format = MultiMesh.TRANSFORM_3D
  mm.use_colors = true
  mm.mesh = Plants.grass(v)
  mm.instance_count = entries.size() / 2
  for k in range(mm.instance_count):
   mm.set_instance_transform(k, entries[k * 2])
   mm.set_instance_color(k, entries[k * 2 + 1])
  var mi := MultiMeshInstance3D.new()
  mi.multimesh = mm
  mi.material_override = material
  mi.visibility_range_end = 76
  mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  add_child(mi)
