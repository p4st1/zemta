"""Шаг 2 пайплайна героев (docs/hero_pipeline.md): скелет v2 и веса.

Отличия от tools/blender/fbx_hero_import.py, чьи таблицу HEROES, геометрию, запекание и
клипы этот скрипт использует:
  * скелет v2: ключицы clavicle.L/R (между грудью и плечом) и носки toe.L/R (стопа идёт
    от лодыжки до подушечки, носок — от подушечки до кончика). Прежние имена костей те же;
  * веса — «тепловые» автовеса Blender (bone heat) вместо весов по расстоянию. Поверх них,
    как раньше, жёсткие и мягкие коробки из HEROES; не больше 4 костей на вершину;
  * клип rom — проверка деформаций (руки вверх/вниз/вперёд, сгиб локтя, плечи, скрут,
    наклон, присед, шаг, носки, поворот головы). Процедурные клипы idle, run, attack,
    cast, death остаются, пока их не заменят клипы с видео;
  * --deliver: что отдать на шаг 3 — <герой>_rigged.fbx/.glb, rom_sheet.png и стартовые
    кадры для генерации видео (A-поза и idle; спереди, 3/4, сбоку; 1080×1920, серый фон).

Запуск:
  Из исходника FBX (как fbx_hero_import.py):
    /Applications/Blender.app/Contents/MacOS/Blender --background --python tools/blender/rig_hero.py -- \
        --hero alchemist --src ~/Downloads/20261210014741_c3cbcb09.fbx --deliver ~/hero_src/alchemist
  Перевесить готовую игровую модель (меш и текстуры из GLB, без повторного запекания):
    ... -- --hero alchemist --glb assets/heroes/alchemist/alchemist.glb --deliver ~/hero_src/alchemist
  --out по умолчанию assets/heroes/<герой>/<герой>.glb.
"""
import argparse, math, shutil, sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fbx_hero_import as base  # noqa: E402
from fbx_hero_import import aim, mirrored, rot, sides  # noqa: E402

# Необязательные поправки скелета v2 к записи в base.HEROES (единицы исходника, правая сторона):
#   clavicle — начало правой ключицы (иначе — у грудины, чуть ниже плеча);
#   ball — подушечка правой стопы (иначе — на 62 % пути от лодыжки к носку, у пола);
#   hand — суставы правой кисти: knuckle, finger_mid, finger_tip (сомкнутые пальцы —
#   одна цепочка), thumb_base, thumb_mid, thumb_tip. Без hand пальцы идут вдоль кисти
#   (костяшки на середине), большого пальца нет.
# Замер Alchemist (2026-12-12): ортографические снимки кисти сверху и спереди; пальцы
# сомкнуты, ладонь вниз, кисть развёрнута вперёд-наружу.
V2 = {
    "alchemist": {
        "hand": {
            "knuckle": (0.3592, 0.1728, 0.8982), "finger_mid": (0.3740, 0.1877, 0.8966),
            "finger_tip": (0.3889, 0.2025, 0.8949), "thumb_base": (0.3227, 0.1566, 0.8912),
            "thumb_mid": (0.3308, 0.1809, 0.8917), "thumb_tip": (0.3381, 0.2012, 0.8923),
        },
    },
}

# Поза покоя: руки опущены на столько градусов от горизонтали (A-поза). Веса считаются
# в ней — так плечи лучше гнутся и вниз (стойка, ходьба), и вверх.
A_POSE_DEGREES = 45.0

FINGERS = ("fingers", "fingers_tip")
THUMB = ("thumb", "thumb_tip")


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hero", required=True, choices=sorted(base.HEROES))
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--src", type=Path, help="исходник FBX")
    source.add_argument("--glb", type=Path, help="готовая модель: взять меш и текстуры")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--deliver", type=Path, help="папка для FBX/GLB, листа ROM и стартовых кадров")
    parser.add_argument("--blend", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.out is None:
        args.out = Path(f"assets/heroes/{args.hero}/{args.hero}.glb")
    return args


# =====================================================================================
# Меш
# =====================================================================================

def mesh_from_glb(path, name):
    """Меш с текстурами из готового GLB; S — по высоте таза старого скелета."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(path.expanduser().resolve()), merge_vertices=True)
    old_rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    hips_z = (old_rig.matrix_world @ old_rig.data.bones["hips"].head_local).z
    base.S = hips_z / base.HERO["spine"][0][2]
    print("SCALE FROM GLB", round(base.S, 4))
    low = next(o for o in bpy.data.objects if o.type == "MESH")
    world = low.matrix_world.copy()
    low.parent = None
    low.matrix_world = world
    low.modifiers.clear()
    low.vertex_groups.clear()
    low.name = name
    old_armature = old_rig.data
    bpy.data.objects.remove(old_rig)
    bpy.data.armatures.remove(old_armature)
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)
    base.activate(low)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    print("LOW TRIS", base.tri_count(low))
    return low


def mesh_from_fbx(path, name, hero):
    high = base.import_source(path, name)
    low = base.make_low(high, name)
    base.bake(high, low, hero)
    bpy.data.objects.remove(high)
    return low


# =====================================================================================
# Скелет v2
# =====================================================================================

def _bones_v2(extra):
    bones = base._bones()
    spine = base.HERO["spine"]
    for side, sign in (("R", 1.0), ("L", -1.0)):
        shoulder = Vector(base.HERO[f"arm.{side}"][0])
        if "clavicle" in extra:
            head = Vector(extra["clavicle"])
            head.x *= sign
        else:
            neck = Vector(spine[3])
            head = Vector((neck.x + (shoulder.x - neck.x) * 0.15,
                           (neck.y + shoulder.y) / 2 + 0.01,
                           shoulder.z - 0.012))
        bones[f"clavicle.{side}"] = (tuple(head), tuple(shoulder), "chest")
        head_, tail_, _ = bones[f"upper_arm.{side}"]
        bones[f"upper_arm.{side}"] = (head_, tail_, f"clavicle.{side}")

        ankle, tip = (Vector(p) for p in base.HERO[f"leg.{side}"][2:4])
        if "ball" in extra:
            ball = Vector(extra["ball"])
            ball.x *= sign
        else:
            ball = ankle.lerp(tip, 0.62)
            ball.z = tip.z + 0.005
        bones[f"foot.{side}"] = (tuple(ankle), tuple(ball), f"shin.{side}")
        bones[f"toe.{side}"] = (tuple(ball), tuple(tip), f"foot.{side}")

        wrist, hand_tip = (Vector(p) for p in base.HERO[f"arm.{side}"][2:4])
        if "hand" in extra:
            def point(key, sign=sign):
                v = Vector(extra["hand"][key])
                v.x *= sign
                return v
            knuckle, mid, tip_ = point("knuckle"), point("finger_mid"), point("finger_tip")
            bones[f"thumb.{side}"] = (tuple(point("thumb_base")), tuple(point("thumb_mid")), f"hand.{side}")
            bones[f"thumb_tip.{side}"] = (tuple(point("thumb_mid")), tuple(point("thumb_tip")), f"thumb.{side}")
        else:
            knuckle, mid, tip_ = (wrist.lerp(hand_tip, t) for t in (0.5, 0.75, 1.0))
        bones[f"hand.{side}"] = (tuple(wrist), tuple(knuckle), f"forearm.{side}")
        bones[f"fingers.{side}"] = (tuple(knuckle), tuple(mid), f"hand.{side}")
        bones[f"fingers_tip.{side}"] = (tuple(mid), tuple(tip_), f"fingers.{side}")
    return bones


def build_rig(name, extra):
    armature = bpy.data.armatures.new(name + "Rig")
    rig = bpy.data.objects.new(name + "Rig", armature)
    bpy.context.scene.collection.objects.link(rig)
    base.activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    tables = ((_bones_v2(extra), True), (base._sockets(), False))
    for table, deform in tables:
        for bone_name, (head, tail, _parent) in table.items():
            bone = armature.edit_bones.new(bone_name)
            bone.head = Vector(head) * base.S
            bone.tail = Vector(tail) * base.S
            bone.use_deform = deform
    for table, _deform in tables:
        for bone_name, (_head, _tail, parent) in table.items():
            if parent:
                armature.edit_bones[bone_name].parent = armature.edit_bones[parent]
    # Ось Z пальцев — к ладони (в T-позе ладони вниз): сгиб — поворот вокруг оси X.
    for bone in armature.edit_bones:
        if bone.name.split(".")[0] in FINGERS + THUMB:
            bone.align_roll(Vector((0, 0, -1)))
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def to_a_pose(low, rig, degrees=A_POSE_DEGREES):
    """Руки вниз на degrees, меш запекается в этой позе, она становится позой покоя."""
    pose = {"upper_arm.R": rot(y=degrees), "upper_arm.L": rot(y=-degrees)}
    deltas = base.resolve(rig, pose)
    base.activate(rig)
    bpy.ops.object.mode_set(mode="POSE")
    for bone in rig.pose.bones:
        r = bone.bone.matrix_local.to_quaternion()
        bone.rotation_mode = "QUATERNION"
        bone.rotation_quaternion = r.inverted() @ deltas[bone.name] @ r
    bpy.ops.object.mode_set(mode="OBJECT")
    base.activate(low)
    bpy.ops.object.modifier_apply(modifier="Armature")
    base.activate(rig)
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    low.vertex_groups.clear()
    print("REST POSE: arms down", degrees, "deg")


# =====================================================================================
# Веса
# =====================================================================================

MAX_INFLUENCES = 4
MIN_WEIGHT = 0.01


def _inside(point, low_corner, high_corner):
    lo = Vector(low_corner) * base.S
    hi = Vector(high_corner) * base.S
    return all(lo[i] <= point[i] <= hi[i] for i in range(3)), lo, hi


# На игровом меше (упрощённом, с незамкнутыми рёбрами) тепловые веса не сходятся вовсе.
# Считаем их на замкнутой копии по вокселям и переносим на игровой меш по ближайшей грани.
HEAT_VOXEL = 0.012


def _heat_proxy(low, rig, voxel):
    proxy = low.copy()
    proxy.data = low.data.copy()
    proxy.name = low.name + "HeatProxy"
    bpy.context.scene.collection.objects.link(proxy)
    base.activate(proxy)
    remesh = proxy.modifiers.new("Remesh", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = voxel
    bpy.ops.object.modifier_apply(modifier=remesh.name)
    bpy.ops.object.select_all(action="DESELECT")
    proxy.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    failed = sum(1 for v in proxy.data.vertices if not any(g.weight > 0 for g in v.groups))
    print("HEAT PROXY voxel", voxel, len(proxy.data.vertices), "verts, failed", failed)
    return proxy, failed / len(proxy.data.vertices)


def _heat_on_proxy(low, rig):
    # Решатель изредка не сходится целиком (так было в одном прогоне из многих) —
    # тогда пробуем другой размер вокселя, а не экспортируем модель без весов.
    for voxel in (HEAT_VOXEL, HEAT_VOXEL * 0.9, HEAT_VOXEL * 1.15):
        proxy, failed = _heat_proxy(low, rig, voxel)
        if failed < 0.02:
            break
        bpy.data.objects.remove(proxy)
    else:
        raise RuntimeError("bone heat failed on the proxy for every voxel size")

    for group in proxy.vertex_groups:
        low.vertex_groups.new(name=group.name)
    base.activate(low)
    transfer = low.modifiers.new("Weights", "DATA_TRANSFER")
    transfer.object = proxy
    transfer.use_vert_data = True
    transfer.data_types_verts = {"VGROUP_WEIGHTS"}
    transfer.vert_mapping = "POLYINTERP_NEAREST"
    transfer.layers_vgroup_select_src = "ALL"
    transfer.layers_vgroup_select_dst = "NAME"
    bpy.ops.object.modifier_apply(modifier=transfer.name)
    bpy.data.objects.remove(proxy)

    low.parent = rig
    low.matrix_parent_inverse = Matrix()
    armature = low.modifiers.new("Armature", "ARMATURE")
    armature.object = rig


SHOULDER_BONES = ("clavicle.", "upper_arm.")


def read_weights(low):
    names = {group.index: group.name for group in low.vertex_groups}
    return {v.index: {names[g.group]: g.weight for g in v.groups if g.weight > 0.0}
            for v in low.data.vertices}


def keep_outside_shoulders(low, t_weights, threshold=0.15):
    """После пересчёта в A-позе новые веса берутся только для плеча: там, где в T-позе
    ключица и плечо вместе весили ≥ threshold. И даже там новые веса не дают предплечью,
    кисти и пальцам вершин, которых те не держали в T-позе. В остальном теле — веса
    T-позы (иначе опущенная рука цепляет пояс, колбы и щипцы)."""
    groups = {group.name: group for group in low.vertex_groups}
    names = {group.index: group.name for group in low.vertex_groups}
    lower_arm = ("forearm.", "hand.") + tuple(stem + "." for stem in FINGERS + THUMB)
    kept = 0
    for vertex in low.data.vertices:
        old = t_weights[vertex.index]
        shoulder = sum(w for name, w in old.items() if name.startswith(SHOULDER_BONES))
        if shoulder >= threshold:
            weights = {names[g.group]: g.weight for g in vertex.groups if g.weight > 0.0}
            weights = {n: w for n, w in weights.items()
                       if not n.startswith(lower_arm) or n in old}
        else:
            weights = old
            kept += 1
        total = sum(weights.values()) or 1.0
        for g in list(vertex.groups):
            low.vertex_groups[g.group].remove([vertex.index])
        for bone_name, weight in weights.items():
            groups[bone_name].add([vertex.index], weight / total, "REPLACE")
    print("A-POSE WEIGHTS on", len(low.data.vertices) - kept, "shoulder verts; T-pose kept on", kept)


def skin(low, rig, rigid_map=None):
    """Тепловые веса, потом коробки HEROES, потом ≤ 4 костей на вершину и нормировка.
    Коробки rigid/props заданы в T-позе: при пересчёте в A-позе передаётся rigid_map
    (вершина → кость) из первого прохода. Возвращает его."""
    _heat_on_proxy(low, rig)
    found = {}

    deform = [bone for bone in rig.data.bones if bone.use_deform]
    for bone in deform:
        if bone.name not in low.vertex_groups:
            low.vertex_groups.new(name=bone.name)
    names = {group.index: group.name for group in low.vertex_groups}
    groups = {group.name: group for group in low.vertex_groups}
    segments = {bone.name: (bone.head_local, bone.tail_local) for bone in deform}

    def nearest(point):
        def distance(bone_name):
            head, tail = segments[bone_name]
            axis = tail - head
            t = max(0.0, min(1.0, (point - head).dot(axis) / axis.length_squared))
            return (point - (head + axis * t)).length
        return min(segments, key=distance)

    unweighted = rigid_count = 0
    for vertex in low.data.vertices:
        weights = {names[g.group]: g.weight for g in vertex.groups if g.weight > 0.0}
        point = vertex.co
        rigid = rigid_map.get(vertex.index) if rigid_map is not None else base._rigid_bone(point)
        if rigid:
            found[vertex.index] = rigid
            weights = {rigid: 1.0}
            rigid_count += 1
        elif not weights:
            weights = {nearest(point): 1.0}
            unweighted += 1
        for low_corner, high_corner, source, target, amount in base.HERO.get("soft", ()):
            inside, lo, hi = _inside(point, low_corner, high_corner)
            if inside:
                share = min(1.0, amount * (point.z - lo.z) / (hi.z - lo.z))
                for bone_name in [n for n in weights if n.startswith(source)]:
                    moved = weights[bone_name] * share
                    weights[bone_name] -= moved
                    weights[target] = weights.get(target, 0.0) + moved
        top = sorted(weights.items(), key=lambda item: -item[1])[:MAX_INFLUENCES]
        top = [(n, w) for n, w in top if w >= MIN_WEIGHT] or top[:1]
        total = sum(w for _n, w in top)
        for group_name in [names[g.group] for g in vertex.groups]:
            groups[group_name].remove([vertex.index])
        for bone_name, weight in top:
            groups[bone_name].add([vertex.index], weight / total, "REPLACE")
    print("UNWEIGHTED (fallback to nearest bone)", unweighted, "RIGID", rigid_count)
    if unweighted > len(low.data.vertices) * 0.05:
        raise RuntimeError(f"{unweighted} vertices without weights — not exporting")
    return found


# =====================================================================================
# Клип rom
# =====================================================================================

def _relaxed_arms(pose):
    left = base.relaxed_left()
    pose.update(left)
    pose.update({name.replace(".L", ".R"): mirrored(value) for name, value in left.items()})
    return pose


def rom_keys():
    """(кадр, (поза, сдвиги)) через каждые 10 кадров."""
    poses = []
    t_pose = {}
    for bone_name in ("upper_arm", "forearm", "hand"):
        sides(t_pose, bone_name, aim(1.0, 0.0, 0.0))
    poses.append((t_pose, {}))                                                 # T-поза
    a_pose = {}
    for bone_name in ("upper_arm", "forearm", "hand"):
        sides(a_pose, bone_name, aim(0.71, 0.0, -0.71))
    poses.append((a_pose, {}))                                                 # A-поза
    poses.append((_relaxed_arms({}), {}))                                      # руки вниз
    up = {}
    for bone_name in ("upper_arm", "forearm", "hand"):
        sides(up, bone_name, aim(0.25, 0.05, 0.97))
    poses.append((up, {}))                                                     # руки вверх
    forward = {}
    for bone_name in ("upper_arm", "forearm", "hand"):
        sides(forward, bone_name, aim(0.12, 1.0, 0.0))
    poses.append((forward, {}))                                                # руки вперёд
    flex = {}
    sides(flex, "forearm", aim(0.15, 0.15, 1.0))
    sides(flex, "hand", aim(0.15, 0.15, 1.0))
    poses.append((flex, {}))                                                   # локти согнуты
    shrug = _relaxed_arms({})
    sides(shrug, "clavicle", aim(0.9, 0.0, 0.45))
    poses.append((shrug, {}))                                                  # плечи вверх
    poses.append((_relaxed_arms({"spine": rot(z=15), "chest": rot(z=25)}), {}))  # скрут
    poses.append((_relaxed_arms({"spine": rot(x=-20), "chest": rot(x=-20)}), {}))  # наклон
    squat = _relaxed_arms({"chest": rot(x=-15)})
    sides(squat, "thigh", aim(0.25, 0.85, -0.45))
    sides(squat, "shin", aim(0.1, -0.35, -1.0))
    sides(squat, "foot", aim(0.08, 1.0, -0.35))
    sides(squat, "toe", aim(0.05, 1.0, 0.0))
    drop = base.HERO["spine"][0][2] * 0.32
    poses.append((squat, {"hips": Vector((0, -0.04, -drop))}))                 # присед
    stride = _relaxed_arms({})
    stride["thigh.R"] = aim(0.05, 0.8, -0.6)
    stride["shin.R"] = aim(0.05, 0.25, -1.0)
    stride["thigh.L"] = aim(-0.05, -0.45, -0.9)
    stride["shin.L"] = aim(-0.05, -0.6, -0.8)
    poses.append((stride, {}))                                                 # широкий шаг
    side_leg = _relaxed_arms({})
    side_leg["thigh.R"] = aim(0.7, 0.0, -0.7)
    side_leg["shin.R"] = aim(0.7, 0.0, -0.7)
    poses.append((side_leg, {}))                                               # нога в сторону
    toes = _relaxed_arms({"neck": rot(z=15), "head": rot(z=35, x=-10)})
    sides(toes, "toe", aim(0.05, 0.6, 0.8))
    poses.append((toes, {}))                                                   # носки, голова
    poses.append((dict(t_pose), {}))
    # Пальцы: открыты, в позе «локти согнуты» — кулак.
    for i, (pose, _locations) in enumerate(poses):
        pose.update(FINGER_POSES["fist"] if ROM_LABELS[i] == "flex" else FINGER_POSES["open"])
    return [(i * 10, pose) for i, pose in enumerate(poses)]


ROM_LABELS = ["T", "A", "down", "up", "forward", "flex", "shrug", "twist", "bend",
              "squat", "stride", "side", "toes_head", "T"]


# =====================================================================================
# Пальцы
# =====================================================================================
# Сгиб в градусах: (две фаланги сомкнутых пальцев, две фаланги большого).
CURLS = {"open": (0, 0), "relaxed": (22, 12), "fist": (80, 40)}
# Какие пальцы в каком клипе.
CLIP_FINGERS = {"idle": "relaxed", "run": "fist", "walk": "relaxed", "attack": "fist",
                "cast": "open", "death": "relaxed"}
FINGER_POSES = {}  # заполняет finger_poses() по готовому скелету


def finger_poses(rig):
    """Позы пальцев (кватернионы для base.resolve) по осям костей в покое."""
    FINGER_POSES.clear()
    for label, (fingers, thumb) in CURLS.items():
        pose = {}
        for bone in rig.data.bones:
            stem = bone.name.split(".")[0]
            if stem in FINGERS + THUMB:
                angle = math.radians(fingers if stem in FINGERS else thumb)
                axis = bone.matrix_local.to_3x3().col[0].normalized()
                pose[bone.name] = Quaternion(axis, angle)
        FINGER_POSES[label] = pose
    return FINGER_POSES


def with_fingers(keys, label):
    return [(f, ({**pose, **FINGER_POSES[label]}, locations)) for f, (pose, locations) in keys]


def base_clips(rig):
    """Процедурные клипы fbx_hero_import (idle, run, attack, cast, death) с пальцами."""
    for build in (base.clip_idle, base.clip_run, base.clip_attack, base.clip_cast, base.clip_death):
        name, keys, _looped = build()
        key_action(rig, name, with_fingers(keys, CLIP_FINGERS.get(name, "relaxed")))


def key_action(rig, name, keys):
    """Как base.make_actions, но для одного клипа: поза → кватернионы → ключи."""
    base.activate(rig)
    bpy.ops.object.mode_set(mode="POSE")
    rest = {bone.name: bone.matrix_local.to_quaternion() for bone in rig.data.bones}
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    rig.animation_data.action = action
    previous = {}
    for frame_number, (pose, locations) in keys:
        deltas = base.resolve(rig, pose)
        for bone in rig.pose.bones:
            bone.rotation_mode = "QUATERNION"
            r = rest[bone.name]
            q = r.inverted() @ deltas[bone.name] @ r
            if bone.name in previous and previous[bone.name].dot(q) < 0.0:
                q.negate()
            previous[bone.name] = q
            bone.rotation_quaternion = q
            bone.location = r.inverted() @ (locations.get(bone.name, Vector()) * base.S)
            bone.keyframe_insert(data_path="rotation_quaternion", frame=frame_number, group=bone.name)
            bone.keyframe_insert(data_path="location", frame=frame_number, group=bone.name)
    rig.animation_data.action = None
    for bone in rig.pose.bones:
        bone.rotation_quaternion = (1, 0, 0, 0)
        bone.location = (0, 0, 0)
    bpy.ops.object.mode_set(mode="OBJECT")
    print("CLIP", name, "frames", keys[-1][0])
    return action


# =====================================================================================
# Рендеры для шага 3
# =====================================================================================

def setup_render():
    scene = bpy.context.scene
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = engine
            break
        except TypeError:
            pass
    scene.view_settings.view_transform = "Standard"
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("Grey")
    world.use_nodes = True
    background = world.node_tree.nodes["Background"]
    background.inputs[0].default_value = (0.32, 0.32, 0.33, 1)
    scene.world = world
    for name, energy, angles in (("Key", 4.0, (50, 10, 35)), ("Fill", 1.5, (60, 0, -140))):
        light = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
        light.data.energy = energy
        light.rotation_euler = [math.radians(a) for a in angles]
        scene.collection.objects.link(light)
    camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    camera.data.type = "ORTHO"
    scene.collection.objects.link(camera)
    scene.camera = camera
    return camera


def pose_at(rig, action, frame):
    rig.animation_data.action = action
    if hasattr(rig.animation_data, "action_slot") and len(getattr(action, "slots", ())):
        rig.animation_data.action_slot = action.slots[0]
    bpy.context.scene.frame_set(frame)


def shoot(camera, path, yaw, size, scale):
    scene = bpy.context.scene
    height = base.HERO["height"]
    direction = Vector((math.sin(math.radians(yaw)), math.cos(math.radians(yaw)), 0))
    center = Vector((0, 0, height * 0.5))
    camera.location = center + direction * 10
    camera.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
    camera.data.ortho_scale = height * scale
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    return path


def stitch(paths, out, columns):
    images = [bpy.data.images.load(str(p)) for p in paths]
    width, height = images[0].size
    rows = math.ceil(len(images) / columns)
    sheet = None
    for i, image in enumerate(images):
        pixels = np.empty(width * height * 4, dtype=np.float32)
        image.pixels.foreach_get(pixels)
        if sheet is None:  # пустые клетки — цветом фона (угловой пиксель первого кадра)
            sheet = np.tile(pixels[:4], (rows * height, columns * width, 1))
        row, column = divmod(i, columns)
        sheet[(rows - 1 - row) * height:(rows - row) * height,
              column * width:(column + 1) * width] = pixels.reshape(height, width, 4)
    result = bpy.data.images.new(out.stem, columns * width, rows * height, alpha=True)
    result.pixels.foreach_set(sheet.ravel())
    result.filepath_raw = str(out)
    result.file_format = "PNG"
    result.save()
    for p in paths:
        Path(p).unlink()


def deliver(low, rig, rom, game_glb, folder, hero):
    folder = folder.expanduser().resolve()
    (folder / "start").mkdir(parents=True, exist_ok=True)
    shutil.copy(game_glb, folder / f"{hero}_rigged.glb")
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.export_scene.fbx(
        filepath=str(folder / f"{hero}_rigged.fbx"), use_selection=True,
        object_types={"ARMATURE", "MESH"}, add_leaf_bones=False,
        bake_anim=True, bake_anim_use_all_actions=True, bake_anim_use_nla_strips=False,
        path_mode="COPY", embed_textures=True,
    )

    camera = setup_render()
    frames = []
    for i, (frame, _pose) in enumerate(rom_keys()):
        pose_at(rig, rom, frame)
        frames.append(shoot(camera, folder / f"rom_{i:02d}.png", 35, (480, 640), 1.25))
    stitch(frames, folder / "rom_sheet.png", 5)

    idle = bpy.data.actions["idle"]
    for label, action, frame in (("apose", rom, 10), ("idle", idle, 0)):
        pose_at(rig, action, frame)
        for view, yaw in (("front", 0), ("34", 35), ("side", 90)):
            shoot(camera, folder / "start" / f"{hero}_{label}_{view}.png", yaw, (1080, 1920), 1.3)
    rig.animation_data.action = None
    print("DELIVERED", folder)


# =====================================================================================

def main():
    args = parse_args()
    base.HERO = base.HEROES[args.hero]
    name = args.hero.capitalize()
    if args.glb:
        low = mesh_from_glb(args.glb, name)
    else:
        low = mesh_from_fbx(args.src, name, args.hero)
    rig = build_rig(name, V2.get(args.hero, {}))
    rigid = skin(low, rig)
    t_weights = read_weights(low)
    to_a_pose(low, rig)
    skin(low, rig, rigid)
    keep_outside_shoulders(low, t_weights)
    bpy.context.scene.render.fps = base.FPS
    rig.animation_data_create()
    finger_poses(rig)
    base_clips(rig)
    rom = key_action(rig, "rom", rom_keys())
    base.export(low, rig, args.out)
    if args.deliver:
        deliver(low, rig, rom, args.out.resolve(), args.deliver, args.hero)
    if args.blend:
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()))


if __name__ == "__main__":
    main()
