"""Тайно Дернул: готовая модель из FBX (генерация, 1,5 млн треугольников, текстуры 4K, без скелета)
→ игровой assets/heroes/tyler/tyler.glb.

Что делает:
  1. Поворачивает лицом вдоль +Y (в Godot это −Z, «вперёд») и масштабирует до HEIGHT метров.
  2. Пересобирает поверхность по вокселям (у генерации внутренние складки) и упрощает её
     до ~TARGET_TRIS треугольников. Развёртку исходника при этом не сохранить (она порезана
     на тысячи кусков), поэтому у новой модели своя развёртка, а цвет и рельеф запекаются
     с исходника (Cycles, «выбранное на активное»).
  3. Ставит скелет по точкам T-позы исходника (замерены срезами меша) и считает веса:
     вершина делится между ближайшей костью и её соседями по цепочке.
  4. Делает клипы idle, run, attack, cast, death (30 FPS) поворотами костей.

Запуск (исходник не в репозитории — 130 МБ):
  /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/tyler_import.py -- \
      --src ~/Downloads/20261208071841_314cb6da.fbx --out assets/heroes/tyler/tyler.glb
"""
import argparse, math, sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Quaternion, Vector

TARGET_TRIS = 16000
VOXEL_SIZE = 0.005
TEXTURE_SIZE = 1024
## Рост с причёской, м (исходник — 1,134 «единицы»).
HEIGHT = 2.2
SOURCE_HEIGHT = 1.134
S = HEIGHT / SOURCE_HEIGHT
FPS = 30


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--src", required=True, type=Path)
    parser.add_argument("--out", default=Path("assets/heroes/tyler/tyler.glb"), type=Path)
    parser.add_argument("--blend", type=Path, help="сохранить и сцену .blend (для проверки поз)")
    return parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])


def activate(obj):
    bpy.ops.object.mode_set(mode="OBJECT") if bpy.context.object and bpy.context.object.mode != "OBJECT" else None
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# =====================================================================================
# 1–2. Геометрия и запекание
# =====================================================================================

def import_source(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(path.expanduser()))
    high = [o for o in bpy.data.objects if o.type == "MESH"][0]
    high.name = "TylerSource"
    activate(high)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # Исходник смотрит в −Y: разворачиваем и масштабируем.
    high.rotation_euler = (0.0, 0.0, math.pi)
    high.scale = (S, S, S)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return high


def make_low(high):
    low = high.copy()
    low.data = high.data.copy()
    low.name = "Tyler"
    bpy.context.scene.collection.objects.link(low)
    # Без старой развёртки и материалов: упрощение не держится за её швы.
    while low.data.uv_layers:
        low.data.uv_layers.remove(low.data.uv_layers[0])
    low.data.materials.clear()
    mesh = bmesh.new()
    mesh.from_mesh(low.data)
    bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=0.0004)
    mesh.to_mesh(low.data)
    mesh.free()
    activate(low)
    # У сгенерированного меша внутренние складки: упрощение на них застревает, а веса
    # скелета не расходятся. Пересобираем замкнутую оболочку по вокселям (5 мм — очки
    # и пальцы ещё целы), её уже упрощаем.
    remesh = low.modifiers.new("Remesh", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = VOXEL_SIZE
    bpy.ops.object.modifier_apply(modifier=remesh.name)
    print("REMESHED TRIS", tri_count(low))
    for _ in range(3):
        tris = tri_count(low)
        if tris <= TARGET_TRIS * 1.08:
            break
        decimate = low.modifiers.new("Decimate", "DECIMATE")
        decimate.ratio = TARGET_TRIS / tris
        decimate.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=decimate.name)
    print("LOW TRIS", tri_count(low))
    bpy.ops.object.shade_smooth()
    # Новая развёртка.
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    return low


def bake(high, low):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 4
    scene.render.bake.use_selected_to_active = True
    scene.render.bake.cage_extrusion = 0.03
    scene.render.bake.max_ray_distance = 0.12
    scene.render.bake.margin = 6

    albedo = bpy.data.images.new("tyler_albedo", TEXTURE_SIZE, TEXTURE_SIZE)
    normal = bpy.data.images.new("tyler_normal", TEXTURE_SIZE, TEXTURE_SIZE)
    normal.colorspace_settings.name = "Non-Color"

    material = bpy.data.materials.new("Tyler")
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    principled = nodes["Principled BSDF"]
    principled.inputs["Roughness"].default_value = 0.72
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


# =====================================================================================
# 3. Скелет
# =====================================================================================

## Кости: имя → (голова, хвост, родитель, деформирует). Точки — в единицах исходника,
## уже развёрнутого лицом в +Y (правая рука — +X), умножаются на S.
def _bones():
    bones = {
        "hips": ((0, 0, 0.330), (0, 0, 0.400), None),
        "spine": ((0, 0, 0.400), (0, 0, 0.470), "hips"),
        "chest": ((0, 0, 0.470), (0, 0, 0.600), "spine"),
        "neck": ((0, 0.005, 0.600), (0, 0.01, 0.660), "chest"),
        "head": ((0, 0.01, 0.660), (0, 0.01, 0.980), "neck"),
    }
    for side, sx in (("R", 1.0), ("L", -1.0)):
        bones[f"upper_arm.{side}"] = ((0.100 * sx, -0.012, 0.567), (0.205 * sx, -0.012, 0.567), "chest")
        bones[f"forearm.{side}"] = ((0.205 * sx, -0.012, 0.567), (0.312 * sx, -0.010, 0.565), f"upper_arm.{side}")
        bones[f"hand.{side}"] = ((0.312 * sx, -0.010, 0.565), (0.450 * sx, 0.010, 0.560), f"forearm.{side}")
        bones[f"thigh.{side}"] = ((0.050 * sx, 0.000, 0.330), (0.072 * sx, 0.000, 0.185), "hips")
        bones[f"shin.{side}"] = ((0.072 * sx, 0.000, 0.185), (0.090 * sx, -0.012, 0.065), f"thigh.{side}")
        bones[f"foot.{side}"] = ((0.090 * sx, -0.012, 0.065), (0.115 * sx, 0.115, 0.020), f"shin.{side}")
    return bones


## Сокеты (без деформации): предмет в кулаке.
SOCKETS = {
    "hand_item.R": ((0.37, 0.02, 0.560), (0.37, 0.06, 0.560), "hand.R"),
    "hand_item.L": ((-0.37, 0.02, 0.560), (-0.37, 0.06, 0.560), "hand.L"),
}


def build_rig(low):
    armature = bpy.data.armatures.new("TylerRig")
    rig = bpy.data.objects.new("TylerRig", armature)
    bpy.context.scene.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for table, deform in ((_bones(), True), (SOCKETS, False)):
        for name, (head, tail, _parent) in table.items():
            bone = armature.edit_bones.new(name)
            bone.head = Vector(head) * S
            bone.tail = Vector(tail) * S
            bone.use_deform = deform
    for table in (_bones(), SOCKETS):
        for name, (_head, _tail, parent) in table.items():
            if parent:
                armature.edit_bones[name].parent = armature.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")

    # Меш — на скелет; веса считаем сами (тепловые веса Blender на этой модели не сходятся).
    low.parent = rig
    modifier = low.modifiers.new("Armature", "ARMATURE")
    modifier.object = rig
    _skin_weights(low, rig)
    return rig


## Вес вершины делится между ближайшей костью и её соседями по цепочке (родитель, дети):
## у сустава две кости одинаково близки — получается плавный сгиб, а кости из другой
## цепочки (вторая нога, рука у бока) вершину не тянут.
WEIGHT_POWER = 6.0


def _skin_weights(low, rig):
    deform = [bone for bone in rig.data.bones if bone.use_deform]
    segments = {bone.name: (bone.head_local.copy(), bone.tail_local.copy()) for bone in deform}
    neighbours = {}
    for bone in deform:
        near = {bone.name}
        if bone.parent and bone.parent.use_deform:
            near.add(bone.parent.name)
        near.update(child.name for child in bone.children if child.use_deform)
        neighbours[bone.name] = near
    groups = {bone.name: low.vertex_groups.new(name=bone.name) for bone in deform}

    def distance(point, name):
        head, tail = segments[name]
        axis = tail - head
        t = max(0.0, min(1.0, (point - head).dot(axis) / axis.length_squared))
        return (point - (head + axis * t)).length

    for vertex in low.data.vertices:
        distances = {name: distance(vertex.co, name) for name in segments}
        nearest = min(distances, key=distances.get)
        weights = {name: 1.0 / (distances[name] + 0.004) ** WEIGHT_POWER for name in neighbours[nearest]}
        total = sum(weights.values())
        for name, weight in weights.items():
            weight /= total
            if weight > 0.02:
                groups[name].add([vertex.index], weight, "REPLACE")


# =====================================================================================
# 4. Анимации
# =====================================================================================
# Поза — словарь «кость → значение»:
#   Vector     — куда кость смотрит (от головы к хвосту) в осях персонажа:
#                X — вправо, Y — вперёд, Z — вверх; так проще всего ставить руки и ноги;
#   Quaternion — поворот относительно родителя (в тех же осях, как если бы родитель
#                стоял в покое); дочерние кости поворачиваются вместе с родителем.
# Плюс сдвиги костей (обычно hips) в метрах исходника до масштаба.

def rot(x=0.0, y=0.0, z=0.0):
    return Euler((math.radians(x), math.radians(y), math.radians(z)), "XYZ").to_quaternion()


def aim(x, y, z):
    return Vector((x, y, z)).normalized()


def mirrored(value):
    """То же для левой стороны (зеркало по X)."""
    if isinstance(value, Vector):
        return Vector((-value.x, value.y, value.z))
    return Quaternion((value.w, value.x, -value.y, -value.z))


def sides(pose, name, value):
    pose[name + ".R"] = value
    pose[name + ".L"] = mirrored(value)


def guard_pose():
    """Боксёрская стойка: руки вниз и чуть вперёд, предплечья вверх, кулаки у подбородка."""
    pose = {"chest": rot(x=8), "neck": rot(x=-4), "head": rot(x=-4)}
    sides(pose, "upper_arm", aim(0.30, 0.38, -0.87))
    sides(pose, "forearm", aim(-0.42, 0.55, 0.72))
    sides(pose, "hand", aim(-0.30, 0.55, 0.78))
    sides(pose, "thigh", aim(0.08, 0.05, -1.0))
    sides(pose, "shin", aim(0.10, -0.12, -1.0))
    sides(pose, "foot", aim(0.15, 1.0, -0.35))
    return pose, {"hips": Vector((0, 0, -0.012))}


def changed(base, values=None, offsets=None):
    pose, locations = base
    pose = dict(pose)
    locations = dict(locations)
    pose.update(values or {})
    for name, v in (offsets or {}).items():
        locations[name] = locations.get(name, Vector()) + v
    return pose, locations


def clip_idle():
    base = guard_pose()
    breathe = changed(base, {"chest": rot(x=5.5), "head": rot(x=-6)}, {"hips": Vector((0, 0, 0.006))})
    return "idle", [(0, base), (30, breathe), (60, base)], True


def clip_run():
    def step(phase):
        # phase 1 — правая нога впереди, −1 — левая; 0 — ноги рядом.
        pose = {"chest": rot(x=14, z=-9 * phase), "hips": rot(z=7 * phase), "head": rot(x=-8)}
        forward = math.sin(math.radians(40 * phase))
        down = -math.cos(math.radians(40 * phase))
        pose["thigh.R"] = aim(0.06, forward, down)
        pose["thigh.L"] = aim(-0.06, -forward, down)
        pose["shin.R"] = aim(0.06, 0.05 if phase > 0 else -0.75, -1.0)
        pose["shin.L"] = aim(-0.06, -0.75 if phase > 0 else 0.05, -1.0)
        if phase == 0:
            sides(pose, "shin", aim(0.06, -0.55, -1.0))
        sides(pose, "foot", aim(0.12, 1.0, -0.4))
        swing = 0.55 * phase
        pose["upper_arm.R"] = aim(0.28, -swing, -0.9)
        pose["upper_arm.L"] = aim(-0.28, swing, -0.9)
        pose["forearm.R"] = aim(-0.15, 0.9 - swing * 0.5, 0.35)
        pose["forearm.L"] = aim(0.15, 0.9 + swing * 0.5, 0.35)
        sides(pose, "hand", aim(-0.1, 0.9, 0.3))
        lift = 0.018 if phase == 0 else -0.028
        return pose, {"hips": Vector((0, 0, lift))}

    return "run", [(0, step(1.0)), (5, step(0.0)), (10, step(-1.0)), (15, step(0.0)), (20, step(1.0))], True


def clip_attack():
    base = guard_pose()
    wind = changed(base, {"chest": rot(x=8, z=-16), "upper_arm.R": aim(0.45, 0.05, -0.85)})
    hit = changed(base, {"chest": rot(x=12, z=24), "upper_arm.R": aim(-0.05, 1.0, 0.08),
                         "forearm.R": aim(-0.08, 1.0, 0.10), "hand.R": aim(-0.08, 1.0, 0.10)},
                  {"hips": Vector((0, 0.02, -0.01))})
    return "attack", [(0, base), (4, wind), (7, hit), (10, hit), (16, base)], False


def clip_cast():
    base = guard_pose()
    raised = changed(base, {"chest": rot(x=-8, z=-14), "upper_arm.R": aim(0.35, -0.35, 0.87),
                            "forearm.R": aim(0.1, -0.6, 0.8), "hand.R": aim(0.1, -0.6, 0.8)})
    thrown = changed(base, {"chest": rot(x=18, z=20), "upper_arm.R": aim(0.05, 1.0, 0.25),
                            "forearm.R": aim(0.0, 1.0, 0.05), "hand.R": aim(0.0, 1.0, 0.0)},
                     {"hips": Vector((0, 0.03, -0.02))})
    return "cast", [(0, base), (6, raised), (10, thrown), (13, thrown), (20, base)], False


def clip_death():
    base = guard_pose()
    stagger = changed(base, {"chest": rot(x=-18), "head": rot(x=-15)}, {"hips": Vector((0, -0.04, -0.03))})
    sides(stagger[0], "upper_arm", aim(0.55, -0.2, -0.6))
    fallen = {"hips": rot(x=80), "chest": rot(x=-6), "head": rot(x=-15, z=25)}
    # Лежит на спине: «вверх» персонажа теперь смотрит назад (−Y).
    sides(fallen, "upper_arm", aim(0.95, -0.15, 0.05))
    sides(fallen, "forearm", aim(0.7, -0.6, 0.1))
    sides(fallen, "hand", aim(0.6, -0.7, 0.1))
    sides(fallen, "thigh", aim(0.12, 0.95, 0.0))
    sides(fallen, "shin", aim(0.15, 1.0, -0.05))
    sides(fallen, "foot", aim(0.2, 0.3, 1.0))
    fallen_key = (fallen, {"hips": Vector((0, -0.20, -0.26))})
    return "death", [(0, base), (8, stagger), (22, fallen_key), (30, fallen_key)], False


def resolve(rig, pose):
    """Поза → повороты костей относительно родителя (в осях персонажа)."""
    deltas = {}
    accumulated = {}
    # Кости в rig.data.bones идут так, что родитель раньше ребёнка.
    for bone in rig.data.bones:
        parent = accumulated.get(bone.parent.name) if bone.parent else Quaternion()
        value = pose.get(bone.name)
        if isinstance(value, Vector):
            rest_direction = (bone.tail_local - bone.head_local).normalized()
            current = parent @ rest_direction
            own = current.rotation_difference(value) @ parent
            deltas[bone.name] = parent.inverted() @ own
        else:
            deltas[bone.name] = value if value is not None else Quaternion()
        accumulated[bone.name] = parent @ deltas[bone.name]
    return deltas


def make_actions(rig):
    scene = bpy.context.scene
    scene.render.fps = FPS
    activate(rig)
    bpy.ops.object.mode_set(mode="POSE")
    rest = {bone.name: bone.matrix_local.to_quaternion() for bone in rig.data.bones}
    rig.animation_data_create()
    for build in (clip_idle, clip_run, clip_attack, clip_cast, clip_death):
        name, keys, looped = build()
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data.action = action
        previous = {}
        for frame, (pose, locations) in keys:
            deltas = resolve(rig, pose)
            for bone in rig.pose.bones:
                bone.rotation_mode = "QUATERNION"
                r = rest[bone.name]
                q = r.inverted() @ deltas[bone.name] @ r
                # Соседние ключи — в одном полушарии, чтобы поворот не шёл «длинным путём».
                if bone.name in previous and previous[bone.name].dot(q) < 0.0:
                    q.negate()
                previous[bone.name] = q
                bone.rotation_quaternion = q
                bone.location = r.inverted() @ (locations.get(bone.name, Vector()) * S)
                bone.keyframe_insert(data_path="rotation_quaternion", frame=frame, group=bone.name)
                bone.keyframe_insert(data_path="location", frame=frame, group=bone.name)
        print("CLIP", name, "frames", keys[-1][0], "loop" if looped else "")
    rig.animation_data.action = None
    for bone in rig.pose.bones:
        bone.rotation_quaternion = Quaternion()
        bone.location = Vector()
    bpy.ops.object.mode_set(mode="OBJECT")


# =====================================================================================

def export(low, rig, path):
    path = path.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", use_selection=True,
        export_yup=True, export_apply=False, export_skins=True,
        export_animations=True, export_animation_mode="ACTIONS",
        export_anim_single_armature=True, export_anim_slide_to_zero=True,
        export_image_format="AUTO",
    )
    print("EXPORTED", path, round(path.stat().st_size / 1e6, 2), "MB")


def main():
    args = parse_args()
    high = import_source(args.src)
    low = make_low(high)
    bake(high, low)
    bpy.data.objects.remove(high)
    rig = build_rig(low)
    make_actions(rig)
    export(low, rig, args.out)
    if args.blend:
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()))


if __name__ == "__main__":
    main()
