"""Готовая модель дерева из FBX или GLB (генерация) → игровой
assets/environment/trees/<дерево>.glb для леса карты.

Тяжёлая модель (~2 млн треугольников) пересобирается, как описано ниже. Лёгкая — с --keep-mesh:
сетка и развёртка остаются как есть, из текстур остаётся только цвет (уменьшенный).

Тот же подход, что tools/blender/fbx_hero_import.py, только без скелета:
  1. Ставит основание ствола в начало координат, пол — z = 0, и масштабирует до --height метров.
  2. Пересобирает поверхность по вокселям (--voxel) и упрощает до ~--target треугольников.
     Просто упростить исходник нельзя: хвоя — тонкие сросшиеся листы, схлопывание упирается
     в ~15 тыс. треугольников. Шаг вокселя должен быть меньше щелей между ветками: всё, что
     уже шага, заливается, и ветки срастаются в пласты (при 4 см ель стала комом).
     Проверка — --preview рядом с рендером исходника.
  3. Своя развёртка; цвет и рельеф запекаются с исходника (Cycles, «выбранное на активное»).
  4. Пишет GLB: одна сетка, материал с цветом и картой нормалей.

Запуск (исходник не в репозитории — 145 МБ):
  /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/tree_import.py -- \\
      --src ~/Downloads/20261210195124_1aee52c9.fbx --out assets/environment/trees/spruce.glb
  Исходники: spruce (ель Зари) — 20261210195124_1aee52c9.fbx (2026-12-10), запуск:
      --src ~/Downloads/20261210195124_1aee52c9.fbx --out assets/environment/trees/spruce.glb \\
      --voxel 0.015 --target 8000
  dry_tree (сухое кривое дерево Мглы) — 20261211005736_0f4ce992.glb (2026-12-11), запуск:
      --src ~/Downloads/20261211005736_0f4ce992.glb --out assets/environment/trees/dry_tree.glb \\
      --keep-mesh --height 3.8 --base-band 0.08,0.16
  poplar (тополь Зари) — 20261211042157_617130f6.glb (2026-12-11), запуск:
      --src ~/Downloads/20261211042157_617130f6.glb --out assets/environment/trees/poplar.glb \\
      --keep-mesh --height 5.0 --widen 1.6
  --widen — во сколько раз шире по горизонтали (исходник слишком узкий для вида сверху).
  --base-band — в какой полосе высоты (доли) искать центр ствола: у дерева с широкими
  корнями — выше корней.
  --preview <файл.png> дополнительно рендерит готовую модель для проверки.
"""
import argparse, math, sys
from pathlib import Path

import bmesh
import bpy

TEXTURE_SIZE = 1024


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--src", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--height", type=float, default=4.4)
    parser.add_argument("--target", type=int, default=3000)
    parser.add_argument("--voxel", type=float, default=0.04)
    parser.add_argument("--keep-mesh", action="store_true")
    parser.add_argument("--base-band", default="0,0.02")
    parser.add_argument("--widen", type=float, default=1.0)
    parser.add_argument("--preview", default="")
    args = parser.parse_args(argv)
    name = Path(args.out).stem
    band = [float(x) for x in args.base_band.split(",")]

    high = import_source(Path(args.src), args.height, band, args.widen)
    if args.keep_mesh:
        high.name = high.data.name = name
        keep_color_only(high, name)
        export(high, Path(args.out))
    else:
        low = make_low(high, name, args.voxel, args.target)
        bake(high, low, name, args.voxel)
        bpy.data.objects.remove(high)
        export(low, Path(args.out))
    if args.preview:
        render_preview(args.height, args.preview)


def activate(obj) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def count_tris(obj) -> int:
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def import_source(path: Path, height: float, band: list, widen: float = 1.0):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = path.expanduser()
    if path.suffix.lower() in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=str(path))
    else:
        bpy.ops.import_scene.fbx(filepath=str(path))
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    meshes = list(bpy.data.objects)
    activate(meshes[0])
    for o in meshes:
        o.select_set(True)
    if len(meshes) > 1:
        bpy.ops.object.join()
    high = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Основание ствола — центр вершин в полосе высот band (по умолчанию самые нижние:
    # земли касается только ствол).
    verts = high.data.vertices
    z_min = min(v.co.z for v in verts)
    z_max = max(v.co.z for v in verts)
    span = z_max - z_min
    low = [v.co for v in verts if z_min + span * band[0] <= v.co.z <= z_min + span * band[1]]
    cx = sum(c.x for c in low) / len(low)
    cy = sum(c.y for c in low) / len(low)
    scale = height / (z_max - z_min)
    high.location = (-cx * scale, -cy * scale, -z_min * scale)
    high.scale = (scale * widen, scale * widen, scale)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    print("TREE source tris=%d scale=%.3f" % (count_tris(high), scale))
    return high


def keep_color_only(obj, name: str) -> None:
    """Из материала исходника — только текстура цвета, уменьшенная; без прозрачности."""
    material = obj.data.materials[0]
    material.name = name
    nodes = material.node_tree.nodes
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    color = bsdf.inputs["Base Color"].links[0].from_node
    for n in list(nodes):
        if n not in (bsdf, color) and n.type != "OUTPUT_MATERIAL":
            nodes.remove(n)
    bsdf.inputs["Roughness"].default_value = 0.9
    bsdf.inputs["Metallic"].default_value = 0.0
    if hasattr(material, "blend_method"):
        material.blend_method = "OPAQUE"
    color.image.scale(TEXTURE_SIZE, TEXTURE_SIZE)
    color.image.name = name + "_albedo"
    color.image.pack()
    print("TREE kept mesh tris=%d" % count_tris(obj))


def make_low(high, name: str, voxel: float, target: int):
    low = high.copy()
    low.data = high.data.copy()
    low.name = name
    low.data.name = name
    bpy.context.scene.collection.objects.link(low)
    while low.data.uv_layers:
        low.data.uv_layers.remove(low.data.uv_layers[0])
    low.data.materials.clear()
    activate(low)
    remesh = low.modifiers.new("Remesh", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = voxel
    bpy.ops.object.modifier_apply(modifier=remesh.name)
    # Отдельные мелкие крошки после вокселей — убрать.
    mesh = bmesh.new()
    mesh.from_mesh(low.data)
    islands = []
    seen = set()
    for face in mesh.faces:
        if face in seen:
            continue
        stack, island = [face], []
        seen.add(face)
        while stack:
            f = stack.pop()
            island.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g not in seen:
                        seen.add(g)
                        stack.append(g)
        islands.append(island)
    crumbs = [f for island in islands if len(island) < 60 for f in island]
    bmesh.ops.delete(mesh, geom=crumbs, context="FACES")
    mesh.to_mesh(low.data)
    mesh.free()
    print("TREE remeshed tris=%d islands=%d crumbs=%d" % (count_tris(low), len(islands), len(crumbs)))
    for _ in range(4):
        tris = count_tris(low)
        if tris <= target * 1.08:
            break
        decimate = low.modifiers.new("Decimate", "DECIMATE")
        decimate.ratio = target / tris
        decimate.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=decimate.name)
    bpy.ops.object.shade_flat()
    radius = max(math.hypot(v.co.x, v.co.y) for v in low.data.vertices)
    print("TREE low tris=%d radius=%.2f" % (count_tris(low), radius))
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    return low


def bake(high, low, name: str, voxel: float) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 4
    scene.render.bake.use_selected_to_active = True
    scene.render.bake.cage_extrusion = voxel * 1.5
    scene.render.bake.max_ray_distance = voxel * 4.0
    scene.render.bake.margin = 6

    albedo = bpy.data.images.new(name + "_albedo", TEXTURE_SIZE, TEXTURE_SIZE)
    normal = bpy.data.images.new(name + "_normal", TEXTURE_SIZE, TEXTURE_SIZE)
    normal.colorspace_settings.name = "Non-Color"

    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = nodes["Principled BSDF"]
    principled.inputs["Roughness"].default_value = 0.9
    principled.inputs["Metallic"].default_value = 0.0
    albedo_node = nodes.new("ShaderNodeTexImage")
    albedo_node.image = albedo
    normal_node = nodes.new("ShaderNodeTexImage")
    normal_node.image = normal
    normal_map = nodes.new("ShaderNodeNormalMap")
    low.data.materials.append(material)

    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    nodes.active = albedo_node
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
    nodes.active = normal_node
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT")

    links.new(albedo_node.outputs["Color"], principled.inputs["Base Color"])
    links.new(normal_node.outputs["Color"], normal_map.inputs["Color"])
    links.new(normal_map.outputs["Normal"], principled.inputs["Normal"])
    for image in (albedo, normal):
        image.pack()


def export(low, path: Path) -> None:
    path = path.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    activate(low)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                              export_yup=True, export_apply=True, export_image_format="AUTO")
    print("TREE saved %s %.2f MB" % (path, path.stat().st_size / 1e6))


def render_preview(height: float, path: str) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = scene.render.resolution_y = 600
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
    cam.data.ortho_scale = height * 1.15
    cam.location = (0.0, -20.0, height * 0.5)
    cam.rotation_euler = (math.radians(90), 0.0, 0.0)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


main()
