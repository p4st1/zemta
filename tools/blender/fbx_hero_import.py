"""Готовая модель героя из FBX (генерация: ~0,5 млн треугольников, PBR-текстуры 2K, T-поза,
без скелета) → игровой assets/heroes/<герой>/<герой>.glb.

Тот же конвейер, что tools/blender/tyler_import.py, но для нескольких героев: точки
суставов, рост, предмет в руке и поза руки с предметом — в таблице HEROES.

Что делает:
  1. Поворачивает лицом вдоль +Y (в Godot это −Z, «вперёд») и масштабирует до height метров.
  2. Пересобирает поверхность по вокселям и упрощает до ~TARGET_TRIS треугольников; своя
     развёртка, цвет и рельеф запекаются с исходника (Cycles, «выбранное на активное»).
  3. Ставит скелет по точкам суставов (замерены по ортографическим снимкам исходника
     с сеткой) и считает веса: вершина делится между ближайшей костью и её соседями по
     цепочке. Предмет в правой руке (шприц, портфель, молоток) целиком висит на hand.R.
  4. Делает клипы idle, run, attack, cast, death (30 FPS, те же кадры, что у Тайлера):
     правая рука держит предмет и бьёт им, левая — машет при беге и колдует.

Запуск (исходники не в репозитории — по 42 МБ):
  /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/fbx_hero_import.py -- \
      --hero butcher --src ~/Downloads/20261209034946_55be3f7c\\ \\(1\\).fbx
  Исходники 2026-12-09: butcher — 20261209034946_55be3f7c (1).fbx, lawyer — 20261209035802_28078686.fbx,
  hammer — 20261209074535_23e5e179.fbx; 2026-12-10: alchemist — 20261210014741_c3cbcb09.fbx
  (2 млн треугольников, текстуры 4K).
  --out по умолчанию assets/heroes/<герой>/<герой>.glb; --blend сохраняет сцену для проверки поз.
"""
import argparse, math, sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

TARGET_TRIS = 16000
VOXEL_SIZE = 0.005
TEXTURE_SIZE = 1024
FPS = 30

# =====================================================================================
# Герои
# =====================================================================================
# Все точки — в единицах исходника, уже развёрнутого лицом в +Y (правая рука — +X),
# пол — z = 0. «spine» — цепочка hips → spine → chest → neck → head (6 точек: начало каждой
# кости и конец головы). Руки: плечо, локоть, запястье, конец кисти. Ноги: тазобедренный
# сустав, колено, лодыжка, носок.
# props — коробки (min, max): вершины внутри целиком на hand.R (предмет в кулаке).
# rigid — необязательно, коробки (min, max, кость): вершины внутри целиком на этой кости.
# soft — необязательно, коробки (min, max, откуда, куда, доля): у вершин внутри часть веса
# костей, чьё имя начинается с «откуда», переходит на кость «куда»; часть растёт от 0 у
# нижней грани, «доля» — её значение у верхней (выше 1 — раньше доходит до целого).
# Юбка: вес бёдер переходит на таз, чтобы она не раздувалась за поднятой ногой.
# hold — поза правой руки с предметом (None — как в исходнике, "empty" — рука пустая и
# опущена, как левая); значения как в позах ниже.
# spread — необязательно, насколько разведены опущенные руки (0,28 по умолчанию).
# lie_height — необязательно, высота таза лёжа в клипе death (0,07 по умолчанию).


HEROES = {
    # Фартук, шприц в поднятой правой руке.
    "butcher": {
        "height": 2.05,
        "spine": [(0, 0, 0.270), (0, 0, 0.330), (0, 0, 0.420), (0, 0.005, 0.585),
                  (0, 0.01, 0.665), (0, 0.01, 1.000)],
        "arm.R": [(0.120, -0.005, 0.580), (0.228, 0.070, 0.496), (0.258, 0.170, 0.575), (0.262, 0.190, 0.650)],
        "arm.L": [(-0.125, -0.005, 0.586), (-0.240, -0.005, 0.586), (-0.348, -0.005, 0.583), (-0.500, 0.000, 0.575)],
        "leg.R": [(0.080, 0.000, 0.270), (0.104, 0.000, 0.145), (0.110, -0.030, 0.060), (0.118, 0.110, 0.020)],
        "leg.L": [(-0.080, 0.000, 0.270), (-0.098, 0.000, 0.145), (-0.104, -0.030, 0.060), (-0.110, 0.110, 0.020)],
        "props": [((0.195, 0.080, 0.640), (0.340, 0.300, 0.860))],
        "hold": None,
    },
    # Костюм, портфель в опущенной правой руке. Корпус сдвинут к −X.
    "lawyer": {
        "height": 2.05,
        "spine": [(-0.05, 0, 0.290), (-0.05, 0, 0.340), (-0.05, 0, 0.420), (-0.05, 0.005, 0.575),
                  (-0.05, 0.01, 0.660), (-0.05, 0.01, 1.020)],
        "arm.R": [(0.085, -0.005, 0.555), (0.280, 0.050, 0.498), (0.268, 0.100, 0.440), (0.258, 0.110, 0.395)],
        "arm.L": [(-0.180, -0.005, 0.535), (-0.300, -0.005, 0.532), (-0.396, -0.005, 0.530), (-0.540, 0.000, 0.515)],
        "leg.R": [(0.030, 0.000, 0.290), (0.036, 0.000, 0.160), (0.040, -0.030, 0.060), (0.046, 0.110, 0.020)],
        "leg.L": [(-0.132, 0.000, 0.290), (-0.138, 0.000, 0.160), (-0.142, -0.030, 0.060), (-0.148, 0.110, 0.020)],
        "props": [((0.140, -0.040, 0.120), (0.440, 0.230, 0.388)),
                  ((0.190, 0.050, 0.388), (0.330, 0.170, 0.430))],
        "hold": None,
    },
    # Качок, молоток в кулаке вытянутой правой руки (T-поза, молоток вертикально).
    "hammer": {
        "height": 2.1,
        "spine": [(-0.015, 0, 0.330), (-0.015, 0, 0.420), (-0.015, 0, 0.500), (-0.015, 0.005, 0.630),
                  (-0.015, 0.01, 0.680), (-0.015, 0.01, 0.840)],
        "arm.R": [(0.140, 0.000, 0.600), (0.290, 0.000, 0.598), (0.354, 0.000, 0.596), (0.420, 0.000, 0.592)],
        "arm.L": [(-0.150, 0.000, 0.600), (-0.310, 0.000, 0.598), (-0.430, 0.000, 0.596), (-0.546, 0.000, 0.592)],
        "leg.R": [(0.080, 0.000, 0.330), (0.090, 0.000, 0.190), (0.094, -0.010, 0.065), (0.100, 0.120, 0.020)],
        "leg.L": [(-0.115, 0.000, 0.330), (-0.128, 0.000, 0.190), (-0.132, -0.010, 0.065), (-0.138, 0.120, 0.020)],
        "props": [((0.348, -0.140, 0.060), (0.520, 0.160, 0.800))],
        # Предплечье вперёд, молоток бойком вперёд-вверх (см. hold_pose).
        "hold": "hammer",
    },
    # Бородатый качок-алхимик, колбы на поясе и перевязи. Руки пустые; в исходнике
    # предплечья вытянуты вперёд (~55° от T-позы), шеи почти нет — трапеции до подбородка.
    "alchemist": {
        "height": 2.05,
        "spine": [(0, -0.02, 0.450), (0, -0.02, 0.560), (0, -0.02, 0.700), (0, -0.03, 0.915),
                  (0, -0.03, 0.965), (0, -0.03, 1.107)],
        "arm.R": [(0.150, -0.020, 0.895), (0.280, 0.035, 0.895), (0.320, 0.120, 0.898), (0.395, 0.205, 0.895)],
        "arm.L": [(-0.150, -0.020, 0.895), (-0.280, 0.035, 0.895), (-0.320, 0.120, 0.898), (-0.395, 0.205, 0.895)],
        "leg.R": [(0.100, -0.020, 0.450), (0.137, -0.044, 0.285), (0.160, -0.025, 0.065), (0.180, 0.125, 0.015)],
        "leg.L": [(-0.100, -0.020, 0.450), (-0.137, -0.044, 0.285), (-0.160, -0.025, 0.065), (-0.180, 0.125, 0.015)],
        "props": [],
        # Колбы, подвешенные к поясу спереди, — целиком на тазу (иначе тянутся за бёдрами).
        "rigid": [((-0.220, 0.050, 0.440), (0.220, 0.250, 0.640), "hips")],
        # Юбка от пояса (~0,65) до подола (~0,43): вес бёдер к поясу уходит на таз; с 0,54
        # и выше бёдра её не тянут совсем, у подола — на треть.
        "soft": [((-0.260, -0.200, 0.380), (0.260, 0.250, 0.700), "thigh", "hips", 2.0)],
        "hold": "empty",
        # Широчайшие огромные: опущенные руки разводим шире, иначе уходят в корпус.
        "spread": 0.55,
        # Корпус толстый: лёжа таз выше над землёй.
        "lie_height": 0.15,
    },
}


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hero", required=True, choices=sorted(HEROES))
    parser.add_argument("--src", required=True, type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--blend", type=Path, help="сохранить и сцену .blend (для проверки поз)")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.out is None:
        args.out = Path(f"assets/heroes/{args.hero}/{args.hero}.glb")
    return args


HERO = {}
S = 1.0


def activate(obj):
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# =====================================================================================
# 1–2. Геометрия и запекание
# =====================================================================================

def import_source(path, name):
    global S
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(path.expanduser()))
    high = [o for o in bpy.data.objects if o.type == "MESH"][0]
    high.name = name + "Source"
    activate(high)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    source_height = max(v.co.z for v in high.data.vertices)
    S = HERO["height"] / source_height
    print("SOURCE HEIGHT", round(source_height, 4), "SCALE", round(S, 4))
    # Исходник смотрит в −Y: разворачиваем и масштабируем.
    high.rotation_euler = (0.0, 0.0, math.pi)
    high.scale = (S, S, S)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return high


def make_low(high, name):
    low = high.copy()
    low.data = high.data.copy()
    low.name = name
    bpy.context.scene.collection.objects.link(low)
    while low.data.uv_layers:
        low.data.uv_layers.remove(low.data.uv_layers[0])
    low.data.materials.clear()
    mesh = bmesh.new()
    mesh.from_mesh(low.data)
    bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=0.0004)
    mesh.to_mesh(low.data)
    mesh.free()
    activate(low)
    # Замкнутая оболочка по вокселям (у генерации внутренние складки), её и упрощаем.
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
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    return low


def bake(high, low, name):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 4
    scene.render.bake.use_selected_to_active = True
    scene.render.bake.cage_extrusion = 0.03
    scene.render.bake.max_ray_distance = 0.12
    scene.render.bake.margin = 6

    albedo = bpy.data.images.new(name + "_albedo", TEXTURE_SIZE, TEXTURE_SIZE)
    normal = bpy.data.images.new(name + "_normal", TEXTURE_SIZE, TEXTURE_SIZE)
    normal.colorspace_settings.name = "Non-Color"

    material = bpy.data.materials.new(name)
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

SPINE = ("hips", "spine", "chest", "neck", "head")


def _bones():
    """Имя → (голова, хвост, родитель) в единицах исходника."""
    bones = {}
    spine = HERO["spine"]
    for i, name in enumerate(SPINE):
        bones[name] = (spine[i], spine[i + 1], SPINE[i - 1] if i else None)
    for side in ("R", "L"):
        arm = HERO[f"arm.{side}"]
        leg = HERO[f"leg.{side}"]
        bones[f"upper_arm.{side}"] = (arm[0], arm[1], "chest")
        bones[f"forearm.{side}"] = (arm[1], arm[2], f"upper_arm.{side}")
        bones[f"hand.{side}"] = (arm[2], arm[3], f"forearm.{side}")
        bones[f"thigh.{side}"] = (leg[0], leg[1], "hips")
        bones[f"shin.{side}"] = (leg[1], leg[2], f"thigh.{side}")
        bones[f"foot.{side}"] = (leg[2], leg[3], f"shin.{side}")
    return bones


def _sockets():
    """Сокеты (без деформации): точка в кулаке."""
    sockets = {}
    for side in ("R", "L"):
        wrist, tip = Vector(HERO[f"arm.{side}"][2]), Vector(HERO[f"arm.{side}"][3])
        grip = wrist.lerp(tip, 0.55)
        sockets[f"hand_item.{side}"] = (tuple(grip), tuple(grip + Vector((0, 0.04, 0))), f"hand.{side}")
    return sockets


def build_rig(low, name):
    armature = bpy.data.armatures.new(name + "Rig")
    rig = bpy.data.objects.new(name + "Rig", armature)
    bpy.context.scene.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for table, deform in ((_bones(), True), (_sockets(), False)):
        for bone_name, (head, tail, _parent) in table.items():
            bone = armature.edit_bones.new(bone_name)
            bone.head = Vector(head) * S
            bone.tail = Vector(tail) * S
            bone.use_deform = deform
    for table in (_bones(), _sockets()):
        for bone_name, (_head, _tail, parent) in table.items():
            if parent:
                armature.edit_bones[bone_name].parent = armature.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")

    low.parent = rig
    modifier = low.modifiers.new("Armature", "ARMATURE")
    modifier.object = rig
    _skin_weights(low, rig)
    return rig


WEIGHT_POWER = 6.0


def _rigid_bone(point):
    """Кость, на которой вершина висит целиком (предмет в руке, подвески), или None."""
    boxes = [(lo, hi, "hand.R") for lo, hi in HERO["props"]] + list(HERO.get("rigid", ()))
    for low_corner, high_corner, bone_name in boxes:
        lo = Vector(low_corner) * S
        hi = Vector(high_corner) * S
        if lo.x <= point.x <= hi.x and lo.y <= point.y <= hi.y and lo.z <= point.z <= hi.z:
            return bone_name
    return None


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

    def distance(point, bone_name):
        head, tail = segments[bone_name]
        axis = tail - head
        t = max(0.0, min(1.0, (point - head).dot(axis) / axis.length_squared))
        return (point - (head + axis * t)).length

    prop_vertices = 0
    for vertex in low.data.vertices:
        rigid = _rigid_bone(vertex.co)
        if rigid:
            groups[rigid].add([vertex.index], 1.0, "REPLACE")
            prop_vertices += 1
            continue
        distances = {bone_name: distance(vertex.co, bone_name) for bone_name in segments}
        nearest = min(distances, key=distances.get)
        weights = {bone_name: 1.0 / (distances[bone_name] + 0.004) ** WEIGHT_POWER
                   for bone_name in neighbours[nearest]}
        total = sum(weights.values())
        weights = {bone_name: weight / total for bone_name, weight in weights.items()}
        for low_corner, high_corner, source, target, amount in HERO.get("soft", ()):
            lo = Vector(low_corner) * S
            hi = Vector(high_corner) * S
            point = vertex.co
            if lo.x <= point.x <= hi.x and lo.y <= point.y <= hi.y and lo.z <= point.z <= hi.z:
                share = min(1.0, amount * (point.z - lo.z) / (hi.z - lo.z))
                for name in [name for name in weights if name.startswith(source)]:
                    moved = weights[name] * share
                    weights[name] -= moved
                    weights[target] = weights.get(target, 0.0) + moved
        for bone_name, weight in weights.items():
            if weight > 0.02:
                groups[bone_name].add([vertex.index], weight, "REPLACE")
    print("PROP VERTICES", prop_vertices)


# =====================================================================================
# 4. Анимации
# =====================================================================================
# Поза — словарь «кость → значение»:
#   Vector     — куда кость смотрит (от головы к хвосту) в осях персонажа:
#                X — вправо, Y — вперёд, Z — вверх;
#   (Vector, Vector) — то же плюс куда смотрит «верх» кости (ось, что в покое ближе всего
#                к +Z): нужно кисти с молотком, чтобы задать, куда смотрит боёк;
#   Quaternion — поворот относительно родителя (в тех же осях, как если бы родитель
#                стоял в покое); дочерние кости поворачиваются вместе с родителем.
# Плюс сдвиги костей (обычно hips) в единицах исходника до масштаба.

def rot(x=0.0, y=0.0, z=0.0):
    return Euler((math.radians(x), math.radians(y), math.radians(z)), "XYZ").to_quaternion()


def aim(x, y, z):
    return Vector((x, y, z)).normalized()


def frame(direction, up):
    return (Vector(direction).normalized(), Vector(up).normalized())


def mirrored(value):
    if isinstance(value, Vector):
        return Vector((-value.x, value.y, value.z))
    if isinstance(value, tuple):
        return (mirrored(value[0]), mirrored(value[1]))
    return Quaternion((value.w, value.x, -value.y, -value.z))


def sides(pose, name, value):
    pose[name + ".R"] = value
    pose[name + ".L"] = mirrored(value)


def hold_pose():
    """Правая рука с предметом в покое."""
    if HERO["hold"] == "hammer":
        return {
            # Рукоять длиннее руки: кулак у пояса, боёк вперёд-вверх, рукоять над землёй.
            "upper_arm.R": aim(0.30, 0.45, -0.85),
            "forearm.R": aim(0.05, 0.90, 0.40),
            "hand.R": frame((0.05, 0.93, -0.37), (0.0, 0.40, 1.0)),
        }
    if HERO["hold"] == "empty":
        return {name.replace(".L", ".R"): mirrored(value) for name, value in relaxed_left().items()}
    return {}


def spread():
    return HERO.get("spread", 0.28)


def relaxed_left():
    k = spread() / 0.28
    return {
        "upper_arm.L": aim(-spread(), 0.02, -0.96),
        "forearm.L": aim(-0.12 * k, 0.35, -0.93),
        "hand.L": aim(-0.10 * k, 0.35, -0.93),
    }


def base_pose():
    pose = {"chest": rot(x=3)}
    pose.update(relaxed_left())
    pose.update(hold_pose())
    return pose, {}


def changed(base, values=None, offsets=None):
    pose, locations = base
    pose = dict(pose)
    locations = dict(locations)
    pose.update(values or {})
    for bone_name, v in (offsets or {}).items():
        locations[bone_name] = locations.get(bone_name, Vector()) + v
    return pose, locations


def clip_idle():
    base = base_pose()
    breathe = changed(base, {"chest": rot(x=0.5), "head": rot(x=-3)}, {"hips": Vector((0, 0, 0.004))})
    return "idle", [(0, base), (30, breathe), (60, base)], True


def clip_run():
    def step(phase):
        pose, _ = base_pose()
        pose.update({"chest": rot(x=10, z=-7 * phase), "hips": rot(z=6 * phase), "head": rot(x=-6)})
        forward = math.sin(math.radians(38 * phase))
        down = -math.cos(math.radians(38 * phase))
        pose["thigh.R"] = aim(0.04, forward, down)
        pose["thigh.L"] = aim(-0.04, -forward, down)
        pose["shin.R"] = aim(0.04, 0.05 if phase > 0 else -0.75, -1.0)
        pose["shin.L"] = aim(-0.04, -0.75 if phase > 0 else 0.05, -1.0)
        if phase == 0:
            sides(pose, "shin", aim(0.04, -0.55, -1.0))
        sides(pose, "foot", aim(0.08, 1.0, -0.35))
        swing = 0.6 * phase
        k = spread() / 0.28
        arm = {"upper_arm": aim(-0.25 * k, swing, -0.9),
               "forearm": aim(-0.12 * k, 0.7 + swing * 0.4, -0.45),
               "hand": aim(-0.1 * k, 0.7 + swing * 0.4, -0.45)}
        for bone_name, value in arm.items():
            pose[bone_name + ".L"] = value
        if HERO["hold"] == "empty":
            # Пустая правая рука машет в противофазе с левой.
            opposite = {"upper_arm": aim(-0.25 * k, -swing, -0.9),
                        "forearm": aim(-0.12 * k, 0.7 - swing * 0.4, -0.45),
                        "hand": aim(-0.1 * k, 0.7 - swing * 0.4, -0.45)}
            for bone_name, value in opposite.items():
                pose[bone_name + ".R"] = mirrored(value)
        lift = 0.014 if phase == 0 else -0.022
        return pose, {"hips": Vector((0, 0, lift))}

    return "run", [(0, step(1.0)), (5, step(0.0)), (10, step(-1.0)), (15, step(0.0)), (20, step(1.0))], True


def clip_attack():
    """Удар предметом сверху вниз правой рукой."""
    base = base_pose()
    wind_values = {"chest": rot(x=-6, z=-18), "upper_arm.R": aim(0.35, -0.20, 0.92),
                   "forearm.R": aim(0.15, -0.65, 0.75), "hand.R": aim(0.15, -0.65, 0.75)}
    hit_values = {"chest": rot(x=16, z=16), "upper_arm.R": aim(0.10, 0.85, -0.25),
                  "forearm.R": aim(0.0, 0.85, -0.55), "hand.R": aim(0.0, 0.80, -0.60)}
    if HERO["hold"] == "hammer":
        wind_values["hand.R"] = frame((0.15, -0.30, 0.95), (0.0, -1.0, -0.3))
        # Боёк вперёд-вниз, рукоять уходит назад над правым плечом.
        hit_values["hand.R"] = frame((0.0, 0.88, 0.47), (-0.30, 0.45, -0.84))
    wind = changed(base, wind_values)
    hit = changed(base, hit_values, {"hips": Vector((0, 0.02, -0.012))})
    return "attack", [(0, base), (4, wind), (7, hit), (10, hit), (16, base)], False


def clip_cast():
    """Свободная левая рука: замах и выброс вперёд."""
    base = base_pose()
    raised = changed(base, {"chest": rot(x=-6, z=14), "upper_arm.L": aim(-0.35, -0.30, 0.88),
                            "forearm.L": aim(-0.1, -0.55, 0.82), "hand.L": aim(-0.1, -0.55, 0.82)})
    thrown = changed(base, {"chest": rot(x=14, z=-18), "upper_arm.L": aim(-0.05, 1.0, 0.25),
                            "forearm.L": aim(0.0, 1.0, 0.08), "hand.L": aim(0.0, 1.0, 0.0)},
                     {"hips": Vector((0, 0.025, -0.015))})
    return "cast", [(0, base), (6, raised), (10, thrown), (13, thrown), (20, base)], False


def clip_death():
    base = base_pose()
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
    # Таз опускается почти до земли (у всех героев разная высота таза).
    drop = HERO["spine"][0][2] - HERO.get("lie_height", 0.07)
    fallen_key = (fallen, {"hips": Vector((0, -0.20, -drop))})
    return "death", [(0, base), (8, stagger), (22, fallen_key), (30, fallen_key)], False


def _rest_up(direction):
    """«Верх» кости в покое: ось мира, ближайшая к +Z, перпендикулярно кости."""
    reference = Vector((0, 0, 1)) if abs(direction.z) < 0.9 else Vector((0, -1, 0))
    return (reference - direction * reference.dot(direction)).normalized()


def _basis(direction, up):
    up = (up - direction * up.dot(direction)).normalized()
    side = direction.cross(up)
    return Matrix((direction, up, side)).transposed()


def resolve(rig, pose):
    """Поза → повороты костей относительно родителя (в осях персонажа)."""
    deltas = {}
    accumulated = {}
    for bone in rig.data.bones:
        parent = accumulated.get(bone.parent.name) if bone.parent else Quaternion()
        value = pose.get(bone.name)
        rest_direction = (bone.tail_local - bone.head_local).normalized()
        if isinstance(value, Vector):
            current = parent @ rest_direction
            own = current.rotation_difference(value) @ parent
            deltas[bone.name] = parent.inverted() @ own
        elif isinstance(value, tuple):
            direction, up = value
            own = (_basis(direction, up) @ _basis(rest_direction, _rest_up(rest_direction)).inverted()).to_quaternion()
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
        clip_name, keys, looped = build()
        action = bpy.data.actions.new(clip_name)
        action.use_fake_user = True
        rig.animation_data.action = action
        previous = {}
        for frame_number, (pose, locations) in keys:
            deltas = resolve(rig, pose)
            for bone in rig.pose.bones:
                bone.rotation_mode = "QUATERNION"
                r = rest[bone.name]
                q = r.inverted() @ deltas[bone.name] @ r
                if bone.name in previous and previous[bone.name].dot(q) < 0.0:
                    q.negate()
                previous[bone.name] = q
                bone.rotation_quaternion = q
                bone.location = r.inverted() @ (locations.get(bone.name, Vector()) * S)
                bone.keyframe_insert(data_path="rotation_quaternion", frame=frame_number, group=bone.name)
                bone.keyframe_insert(data_path="location", frame=frame_number, group=bone.name)
        print("CLIP", clip_name, "frames", keys[-1][0], "loop" if looped else "")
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
    global HERO
    args = parse_args()
    HERO = HEROES[args.hero]
    name = args.hero.capitalize()
    high = import_source(args.src, name)
    low = make_low(high, name)
    bake(high, low, args.hero)
    bpy.data.objects.remove(high)
    rig = build_rig(low, name)
    make_actions(rig)
    export(low, rig, args.out)
    if args.blend:
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()))


if __name__ == "__main__":
    main()
