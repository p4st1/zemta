"""Готовая модель трона (GLB из генерации, одна сетка) → assets/environment/buildings/<трон>.glb
из отдельных частей, которые Core (scripts/units/core.gd) анимирует и рушит.

  1. Ось трона — центр основания (по горизонтали), пол — z = 0; масштаб — внешний радиус
     основания = --radius метров.
  2. Сетка режется на связные куски. Швы развёртки GLB режут вершины — куски ищутся по
     совпадающим положениям вершин, а сама сетка (и её развёртка) не склеивается.
  3. Куски раскладываются по частям (доли — от высоты H и радиуса основания R):
       Crystal   — кусок с наибольшим размахом по высоте; начало — в его центре;
       RingTop   — кольца выше 0.65 H, RingLow — остальные куски выше 0.4 H; начало — на оси
                   на высоте центра кристалла (кольца вращаются вокруг оси и качаются с ним);
       Obelisk0…3 — дальше 0.7 R от оси и выше 0.2 H; начало — в центре низа (падают наружу);
       Altar     — плоский диск у оси над полом (разлетается при разрушении);
       Base      — всё остальное (остаётся руинами).
  4. RingTop упрощается до --ring-target треугольников (в генерации кольцо — 7 тыс.).
  5. Пишет GLB: части — отдельные узлы, общий материал исходника (цвет, металл/шерох., нормали;
     текстуры — JPEG, иначе файл 12 МБ).

Запуск:
  /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/throne_import.py -- \\
      --src ~/Downloads/20261211183123_c437f76a.glb --out assets/environment/buildings/throne_dawn.glb
  Исходники (2026-12-11, одна и та же геометрия, разные текстуры):
      throne_dawn — 20261211183123_c437f76a.glb, throne_dusk — 20261211184016_9ab76b59.glb.
  --preview <файл.png> дополнительно рендерит готовую модель.
"""
import argparse, math, sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--src", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--radius", type=float, default=4.6)
    parser.add_argument("--ring-target", type=int, default=1500)
    parser.add_argument("--preview", default="")
    args = parser.parse_args(argv)

    source = import_source(Path(args.src))
    groups = components(source)
    parts = classify(source, groups)
    crystal = normalize(source, parts, args.radius)
    objects = split(source, parts, crystal)
    decimate(objects["RingTop"], args.ring_target)
    for name in sorted(objects):
        o = objects[name]
        print("THRONE part %-9s tris=%6d origin=(%.2f, %.2f, %.2f)" % (name, tris(o), *o.location))
    print("THRONE total tris=%d crystal_center=%.2f m height=%.2f m" % (
        sum(tris(o) for o in objects.values()), crystal.z, max(top(o) for o in objects.values())))
    export(list(objects.values()), Path(args.out))
    if args.preview:
        render_preview(args.radius, args.preview)


def tris(o) -> int:
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def top(o) -> float:
    return max((o.matrix_world @ v.co).z for v in o.data.vertices)


def import_source(path: Path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path.expanduser()))
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    meshes = list(bpy.data.objects)
    assert len(meshes) == 1, "ожидалась одна сетка, а их %d" % len(meshes)
    source = meshes[0]
    bpy.context.view_layer.objects.active = source
    source.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return source


def components(obj) -> list:
    """Связные куски: списки номеров граней. Вершины с одним положением считаются одной."""
    mesh = obj.data
    parent = list(range(len(mesh.vertices)))

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    def union(a: int, b: int) -> None:
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[ra] = rb

    first = {}
    for v in mesh.vertices:
        key = (round(v.co.x, 5), round(v.co.y, 5), round(v.co.z, 5))
        if key in first:
            union(v.index, first[key])
        else:
            first[key] = v.index
    for p in mesh.polygons:
        for i in p.vertices[1:]:
            union(p.vertices[0], i)
    groups = {}
    for p in mesh.polygons:
        groups.setdefault(find(p.vertices[0]), []).append(p.index)
    return list(groups.values())


def bounds(obj, faces: list) -> tuple:
    mesh = obj.data
    verts = {i for f in faces for i in mesh.polygons[f].vertices}
    cos = [mesh.vertices[i].co for i in verts]
    lo = Vector((min(c.x for c in cos), min(c.y for c in cos), min(c.z for c in cos)))
    hi = Vector((max(c.x for c in cos), max(c.y for c in cos), max(c.z for c in cos)))
    return lo, hi


def classify(obj, groups: list) -> dict:
    info = [(g, *bounds(obj, g)) for g in groups]
    crystal = max(info, key=lambda t: t[2].z - t[1].z)
    xs = [v.co.x for v in obj.data.vertices]
    ys = [v.co.y for v in obj.data.vertices]
    axis = Vector(((min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5, 0.0))
    z0 = min(t[1].z for t in info)
    height = max(t[2].z for t in info) - z0

    def radial(lo: Vector, hi: Vector) -> float:
        c = (lo + hi) * 0.5
        return math.hypot(c.x - axis.x, c.y - axis.y)

    radius = max(math.hypot(v.co.x - axis.x, v.co.y - axis.y) for v in obj.data.vertices)
    parts = {"Crystal": crystal[0], "RingTop": [], "RingLow": [], "Altar": [], "Base": []}
    obelisks = []
    for g, lo, hi in info:
        if g is crystal[0]:
            continue
        if lo.z - z0 > 0.65 * height:
            parts["RingTop"] += g
        elif lo.z - z0 > 0.4 * height:
            parts["RingLow"] += g
        elif radial(lo, hi) > 0.7 * radius and hi.z - z0 > 0.2 * height:
            obelisks.append((math.atan2(lo.y + hi.y - 2 * axis.y, lo.x + hi.x - 2 * axis.x), g))
        elif radial(lo, hi) < 0.1 * radius and lo.z - z0 > 0.05 * height and hi.z - z0 < 0.2 * height:
            parts["Altar"] += g
        else:
            parts["Base"] += g
    assert len(obelisks) == 4, "ожидалось 4 обелиска, найдено %d" % len(obelisks)
    for i, (_, g) in enumerate(sorted(obelisks, key=lambda t: t[0])):
        parts["Obelisk%d" % i] = g
    for name, faces in parts.items():
        assert faces, "не нашлась часть " + name
    obj["axis"] = (axis.x, axis.y, z0)
    obj["base_radius"] = radius
    return parts


def normalize(obj, parts: dict, radius: float) -> Vector:
    """Ось → (0, 0), пол → 0, радиус основания → radius. Возвращает центр кристалла."""
    ax, ay, z0 = obj["axis"]
    scale = radius / obj["base_radius"]
    obj.data.transform(Matrix.Scale(scale, 4) @ Matrix.Translation((-ax, -ay, -z0)))
    lo, hi = bounds(obj, parts["Crystal"])
    print("THRONE scale=%.3f" % scale)
    return (lo + hi) * 0.5


def split(source, parts: dict, crystal: Vector) -> dict:
    objects = {}
    for name, faces in parts.items():
        keep = set(faces)
        obj = source.copy()
        obj.data = source.data.copy()
        obj.name = obj.data.name = name
        bpy.context.scene.collection.objects.link(obj)
        mesh = bmesh.new()
        mesh.from_mesh(obj.data)
        mesh.faces.ensure_lookup_table()
        bmesh.ops.delete(mesh, geom=[f for f in mesh.faces if f.index not in keep], context="FACES")
        mesh.to_mesh(obj.data)
        mesh.free()
        if name.startswith("Obelisk"):
            lo, hi = bounds(obj, range(len(obj.data.polygons)))
            pivot = Vector(((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, lo.z))
        elif name == "Crystal":
            pivot = crystal.copy()
        elif name in ("RingTop", "RingLow"):
            pivot = Vector((0.0, 0.0, crystal.z))
        else:
            pivot = Vector((0.0, 0.0, 0.0))
        obj.data.transform(Matrix.Translation(-pivot))
        obj.location = pivot
        objects[name] = obj
    bpy.data.objects.remove(source)
    return objects


def decimate(obj, target: int) -> None:
    if tris(obj) <= target:
        return
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    modifier = obj.modifiers.new("Decimate", "DECIMATE")
    modifier.ratio = target / tris(obj)
    modifier.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def export(objects: list, path: Path) -> None:
    path = path.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                              export_yup=True, export_apply=True, export_image_format="JPEG",
                              export_jpeg_quality=90)
    print("THRONE saved %s %.2f MB" % (path, path.stat().st_size / 1e6))


def render_preview(radius: float, path: str) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 900
    scene.render.resolution_y = 700
    world = bpy.data.worlds.new("w")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.6, 0.65, 0.7, 1.0)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(50), 0.0, math.radians(30))
    sun.data.energy = 3.0
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = radius * 2.6
    pitch = math.radians(60)
    cam.location = (0.0, -40.0 * math.sin(pitch), radius * 0.9 + 40.0 * math.cos(pitch))
    cam.rotation_euler = (pitch, 0.0, 0.0)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


main()
