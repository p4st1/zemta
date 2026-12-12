"""Шаг 4 пайплайна героев (docs/hero_pipeline.md): суставы с видео → клип на скелете v2.

Вход — JSON от tools/anim/track_video.py с двумя синхронными ракурсами «сбоку» и
«спереди» (герой в профиль смотрит вправо, к камере — правым боком) и сцена рига
от tools/blender/rig_hero.py (--blend).

Что делает:
  1. Нормирует оба ракурса (начало — средний центр таза, единица — длина корпуса).
  2. Сбоку трекер путает левые и правые конечности: на каждом кадре выбирает, какая
     метка — ближняя к камере (правая), по согласию высот с видом спереди и по
     плавности движения (Витерби по двум состояниям).
  3. Цикл: усреднение (медиана) повторов цикла по фазе. Период берётся из --period или
     ищется по автокорреляции разницы высот лодыжек спереди.
  4. 3D-точки: X (ширина) — спереди, Y (вперёд) и Z (высота) — сбоку. Дальние (левые) конечности сбоку
     видны плохо, поэтому их Y — это Y ближней стороны через полцикла (ходьба симметрична).
  5. Сглаживание по кругу, направления костей → позы → ключи (через base.resolve).
     Корпус — отклонение от средней позы цикла; стопа и носок — поворот относительно
     стопы в опоре. Кисти идут за предплечьем.
  6. Таз: боковое покачивание с видео, высота — так, чтобы нижняя точка стоп была на полу.
  7. Экспорт GLB, сохранение сцены; --compare — лист «кадр видео | риг» по фазам.

Запуск:
  /Applications/Blender.app/Contents/MacOS/Blender --background ~/hero_src/alchemist/alchemist_rig.blend \
      --python tools/blender/apply_motion.py -- --hero alchemist --track walk_track.json --clip walk \
      --frames-dir frames/ --compare walk_compare.png
"""
import argparse, json, math, sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fbx_hero_import as base  # noqa: E402
import rig_hero  # noqa: E402

# Точки MediaPipe Pose.
NOSE, EAR_L, EAR_R = 0, 7, 8
L = {"shoulder": 11, "elbow": 13, "wrist": 15, "hip": 23, "knee": 25, "ankle": 27, "heel": 29, "toe": 31}
R = {"shoulder": 12, "elbow": 14, "wrist": 16, "hip": 24, "knee": 26, "ankle": 28, "heel": 30, "toe": 32}
LEG_L, LEG_R = [23, 25, 27, 29, 31], [24, 26, 28, 30, 32]
ARM_L, ARM_R = [11, 13, 15, 17, 19, 21], [12, 14, 16, 18, 20, 22]


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hero", required=True)
    parser.add_argument("--track", required=True, type=Path)
    parser.add_argument("--clip", required=True)
    parser.add_argument("--period", type=int, help="кадров в цикле (иначе — автоматически)")
    parser.add_argument("--key-step", type=int, default=2, help="ключ каждые N кадров")
    parser.add_argument("--smooth", type=float, default=1.2, help="сигма сглаживания, кадры")
    parser.add_argument("--sway", type=float, default=0.8, help="доля бокового покачивания таза")
    parser.add_argument("--twist", type=float, default=0.25, help="доля поворота таза и плеч")
    parser.add_argument("--wrist-width", type=float, default=0.5,
                        help="доля ширины кисти спереди (остальное — как у локтя)")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--frames-dir", type=Path, help="кадры видео (для листа сравнения)")
    parser.add_argument("--compare", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    if args.out is None:
        args.out = Path(f"assets/heroes/{args.hero}/{args.hero}.glb")
    return args


# =====================================================================================
# 1–4. Трекинг → 3D-точки цикла
# =====================================================================================

def normalized(frames):
    """(T, 33, 3) → x, y в длинах корпуса от среднего центра таза; видимость как есть."""
    a = np.array(frames, dtype=np.float64)
    hips = (a[:, 23, :2] + a[:, 24, :2]) / 2
    shoulders = (a[:, 11, :2] + a[:, 12, :2]) / 2
    unit = np.mean(np.linalg.norm(shoulders - hips, axis=1))
    out = a.copy()
    out[:, :, :2] = (a[:, :, :2] - hips.mean(axis=0)) / unit
    return out


def viterbi(unary, pair):
    """unary: (T, 2); pair(t, a, b) — цена перехода из состояния a на t-1 в b на t."""
    T = len(unary)
    cost = unary[0].copy()
    back = np.zeros((T, 2), dtype=int)
    for t in range(1, T):
        new = np.empty(2)
        for b in range(2):
            options = [cost[a] + pair(t, a, b) for a in range(2)]
            back[t, b] = int(np.argmin(options))
            new[b] = min(options) + unary[t, b]
        cost = new
    states = np.zeros(T, dtype=int)
    states[-1] = int(np.argmin(cost))
    for t in range(T - 1, 0, -1):
        states[t - 1] = back[t, states[t]]
    return states


def swapped(points, left, right, swap):
    out = points.copy()
    for t in np.where(swap)[0]:
        out[t, left], out[t, right] = points[t, right], points[t, left]
    return out


def fix_side_labels(side, front):
    """Какая из меток сбоку — правая (ближняя) нога и рука."""
    def leg_pair(t, a, b):
        prev = swapped(side[t - 1:t], LEG_L, LEG_R, np.array([a == 1]))[0]
        cur = swapped(side[t:t + 1], LEG_L, LEG_R, np.array([b == 1]))[0]
        return 4.0 * np.sum((prev[LEG_L + LEG_R, :2] - cur[LEG_L + LEG_R, :2]) ** 2)

    unary = np.zeros((len(side), 2))
    for t in range(len(side)):
        front_diff = front[t, [25, 27, 29], 1] - front[t, [26, 28, 30], 1]
        side_diff = side[t, [25, 27, 29], 1] - side[t, [26, 28, 30], 1]
        unary[t, 0] = np.sum((side_diff - front_diff) ** 2)
        unary[t, 1] = np.sum((-side_diff - front_diff) ** 2)
    legs = viterbi(unary, leg_pair)
    side = swapped(side, LEG_L, LEG_R, legs.astype(bool))

    def arm_pair(t, a, b):
        prev = swapped(side[t - 1:t], ARM_L, ARM_R, np.array([a == 1]))[0]
        cur = swapped(side[t:t + 1], ARM_L, ARM_R, np.array([b == 1]))[0]
        return 4.0 * np.sum((prev[ARM_L + ARM_R, :2] - cur[ARM_L + ARM_R, :2]) ** 2)

    unary = np.zeros((len(side), 2))
    for t in range(len(side)):
        legs_forward = side[t, 28, 0] - side[t, 27, 0]
        arms_forward = side[t, 16, 0] - side[t, 15, 0]
        # При ходьбе вперёд выходит рука, противоположная выставленной ноге.
        unary[t, 0] = max(0.0, arms_forward * legs_forward)
        unary[t, 1] = max(0.0, -arms_forward * legs_forward)
    arms = viterbi(unary, arm_pair)
    print("SIDE SWAPS legs", int(legs.sum()), "arms", int(arms.sum()), "of", len(side))
    return swapped(side, ARM_L, ARM_R, arms.astype(bool))


def find_period(front, low=20, high=80):
    signal = front[:, 27, 1] - front[:, 28, 1]
    signal = signal - signal.mean()
    scores = {lag: np.mean(signal[:-lag] * signal[lag:]) for lag in range(low, min(high, len(signal) // 2))}
    return max(scores, key=scores.get)


def phase_median(a, period):
    out = np.empty((period,) + a.shape[1:])
    for p in range(period):
        out[p] = np.median(a[p::period], axis=0)
    return out


def circular_smooth(a, sigma):
    if sigma <= 0:
        return a
    n = len(a)
    radius = int(math.ceil(sigma * 3))
    kernel = np.exp(-0.5 * (np.arange(-radius, radius + 1) / sigma) ** 2)
    kernel /= kernel.sum()
    out = np.zeros_like(a)
    for k, w in zip(range(-radius, radius + 1), kernel):
        out += w * np.roll(a, k, axis=0)
    return out


def cycle_points(track, period=None, sigma=1.2):
    """→ (период, словарь имя → массив (P, 3) в осях героя, в длинах корпуса)."""
    side = normalized(track["views"]["side"]["frames"])
    front = normalized(track["views"]["front"]["frames"])
    face = 1.0 if np.mean(side[:, NOSE, 0] - (side[:, EAR_L, 0] + side[:, EAR_R, 0]) / 2) > 0 else -1.0
    side = fix_side_labels(side, front)
    period = period or find_period(front)
    print("PERIOD", period, "frames; side view faces", "right" if face > 0 else "left")
    side_c = phase_median(side, period)
    front_c = phase_median(front, period)
    half = period // 2
    points = {}
    for name in R:
        for tag, table, shift in (("R", R, 0), ("L", L, half)):
            # Спереди берём только ширину: высоты там искажены перспективой (камера выше
            # таза — ноги короче) и кисти у массивного корпуса теряются.
            x = -front_c[:, table[name], 0]
            y = face * np.roll(side_c[:, R[name], 0], -shift)
            z = -np.roll(side_c[:, R[name], 1], -shift)
            points[f"{name}.{tag}"] = circular_smooth(np.stack([x, y, z], axis=1), sigma)
    return period, points


def resample_cycle(points, period, new_period):
    """Цикл из period кадров видео → new_period кадров клипа (по кругу, линейно)."""
    if new_period == period:
        return points
    t_old = np.arange(period + 1)
    t_new = np.arange(new_period) * period / new_period
    out = {}
    for name, a in points.items():
        wrapped = np.vstack([a, a[:1]])
        out[name] = np.stack([np.interp(t_new, t_old, wrapped[:, k]) for k in range(3)], axis=1)
    return out


# =====================================================================================
# 5. Позы
# =====================================================================================

def _v(a):
    return Vector(tuple(float(c) for c in a))


def _basis_quat(x_axis, up):
    x_axis = x_axis.normalized()
    up = (up - x_axis * up.dot(x_axis)).normalized()
    y_axis = up.cross(x_axis)
    return Matrix((x_axis, y_axis, up)).transposed().to_quaternion()


def _mean_quat(quats):
    ref = quats[0]
    total = Vector((0, 0, 0, 0))
    for q in quats:
        v = Vector(q) if q.dot(ref) >= 0 else -Vector(q)
        total += v
    return Quaternion(total.normalized())


def leg_ik(rig, side, hip, knee, ankle, scale):
    """Направления бедра и голени: стопа там же относительно бедра, что в видео
    (в длинах ноги), колено — в ту же сторону, что в видео. scale: метры рига на
    единицу видео."""
    a = rig.data.bones[f"thigh.{side}"].length
    b = rig.data.bones[f"shin.{side}"].length
    reach = (ankle - hip) * scale
    d = min(reach.length, (a + b) * 0.999)
    u = reach.normalized()
    pole = (knee - hip) - u * (knee - hip).dot(u)
    if pole.length < 1e-6:
        pole = Vector((0, 1, 0)) - u * u.y
    w = pole.normalized()
    cos_hip = max(-1.0, min(1.0, (a * a + d * d - b * b) / (2 * a * d)))
    sin_hip = math.sqrt(1 - cos_hip * cos_hip)
    knee_point = u * (a * cos_hip) + w * (a * sin_hip)
    return knee_point.normalized(), (u * d - knee_point).normalized()


def limit_foot_pitch(rig, side, turn, lift):
    """Ослабляет поворот стопы, пока кончик носка не опускается ниже, чем в покое
    (lift — подъём лодыжки над полом в метрах)."""
    foot, toe = rig.data.bones[f"foot.{side}"], rig.data.bones[f"toe.{side}"]
    rest_drop = (toe.tail_local - foot.head_local).z

    def drop(q):
        return (q @ (foot.tail_local - foot.head_local) + q @ (toe.tail_local - toe.head_local)).z

    if drop(turn) >= rest_drop - lift:
        return turn
    low, high = 0.0, 1.0
    for _ in range(20):
        mid = (low + high) / 2
        if drop(Quaternion().slerp(turn, mid)) >= rest_drop - lift:
            low = mid
        else:
            high = mid
    return Quaternion().slerp(turn, low)


def build_poses(points, period, rig, unit_src, sway, twist, wrist_width):
    """Позы (словари для base.resolve) и боковые сдвиги таза по фазам."""
    rest_dir = {b.name: (b.tail_local - b.head_local).normalized() for b in rig.data.bones}
    P = lambda name, p: _v(points[name][p])  # noqa: E731

    pelvis, chest = [], []
    for p in range(period):
        hip_axis = P("hip.R", p) - P("hip.L", p)
        shoulder_axis = P("shoulder.R", p) - P("shoulder.L", p)
        hip_mid = (P("hip.R", p) + P("hip.L", p)) / 2
        torso = (P("shoulder.R", p) + P("shoulder.L", p)) / 2 - hip_mid
        pelvis.append(_basis_quat(hip_axis, Vector((0, 0, 1))))
        chest.append(_basis_quat(shoulder_axis, torso))
    pelvis_mean_inv = _mean_quat(pelvis).inverted()
    chest_mean_inv = _mean_quat(chest).inverted()

    # Стопа в опоре (лодыжка ниже всего) — нулевой поворот стопы.
    foot_ref = {}
    for side in ("R", "L"):
        lowest = int(np.argmin(points[f"ankle.{side}"][:, 2]))
        foot_ref[side] = (P(f"toe.{side}", lowest) - P(f"ankle.{side}", lowest)).normalized()
    ankle_floor = {s: points[f"ankle.{s}"][:, 2].min() for s in ("R", "L")}

    # Нога в видео (от точки «бедро» трекера) длиннее ноги рига в длинах корпуса: трекер
    # ставит бедро выше сустава. Стопу переносим по длине ноги, колено ставит IK.
    video_leg = np.mean([np.linalg.norm(points[f"knee.{s}"] - points[f"hip.{s}"], axis=1)
                         + np.linalg.norm(points[f"ankle.{s}"] - points[f"knee.{s}"], axis=1) for s in ("R", "L")])
    rig_leg = rig.data.bones["thigh.R"].length + rig.data.bones["shin.R"].length
    leg_scale = rig_leg / video_leg
    print("LEG video %.2f rig %.2f torso units" % (video_leg, rig_leg / base.S / unit_src))

    hip_mid_x = (points["hip.R"][:, 0] + points["hip.L"][:, 0]) / 2
    hip_mid_x = hip_mid_x - hip_mid_x.mean()

    poses = []
    for p in range(period):
        # Поворот таза и плеч сбоку берётся из глубины, а она у трекера самая шумная:
        # оставляем только долю twist.
        hips = Quaternion().slerp(pelvis[p] @ pelvis_mean_inv, twist)
        upper = Quaternion().slerp(chest[p] @ chest_mean_inv, twist)
        bend = hips.inverted() @ upper
        half = Quaternion().slerp(bend, 0.5)
        pose = {"hips": hips, "spine": half, "chest": half,
                # Голова смотрит вперёд: гасит поворот корпуса.
                "head": Quaternion().slerp(upper.inverted(), 0.6)}
        for side in ("R", "L"):
            shoulder, elbow, wrist = (P(f"{n}.{side}", p) for n in ("shoulder", "elbow", "wrist"))
            # Кисти у массивного корпуса спереди трекер теряет: ширину кисти тянем к локтю.
            wrist.x = elbow.x + (wrist.x - elbow.x) * wrist_width
            hip, knee, ankle, toe = (P(f"{n}.{side}", p) for n in ("hip", "knee", "ankle", "toe"))
            pose[f"upper_arm.{side}"] = (elbow - shoulder).normalized()
            pose[f"forearm.{side}"] = (wrist - elbow).normalized()
            pose[f"hand.{side}"] = (wrist - elbow).normalized()
            thigh, shin = leg_ik(rig, side, hip, knee, ankle, leg_scale)
            pose[f"thigh.{side}"] = thigh
            pose[f"shin.{side}"] = shin
            turn = foot_ref[side].rotation_difference((toe - ankle).normalized())
            # У рига стопа длиннее относительно подъёма лодыжки, чем в видео: не даём
            # носку уйти под пол — уменьшаем наклон стопы, пока кончик не выше пола.
            lift = (ankle.z - ankle_floor[side]) * leg_scale
            turn = limit_foot_pitch(rig, side, turn, lift)
            pose[f"foot.{side}"] = turn @ rest_dir[f"foot.{side}"]
            toe_dir = turn @ rest_dir[f"toe.{side}"]
            if ankle.z < ankle_floor[side] + 0.12 and toe_dir.z < 0:
                toe_dir = Vector((toe_dir.x, toe_dir.y, 0)).normalized()  # носок лежит на полу
            pose[f"toe.{side}"] = toe_dir
        shift = Vector((float(hip_mid_x[p]) * unit_src * sway, 0, 0))
        poses.append((pose, shift))
    return poses


# =====================================================================================
# 6. Ключи и пол
# =====================================================================================

def foot_floor(rig):
    lowest = math.inf
    for side in ("R", "L"):
        for bone_name, attr in ((f"foot.{side}", "head"), (f"toe.{side}", "head"), (f"toe.{side}", "tail")):
            lowest = min(lowest, (rig.matrix_world @ getattr(rig.pose.bones[bone_name], attr)).z)
    return lowest


def key_clip(rig, name, poses, step, drops=None):
    period = len(poses)
    frames = list(range(0, period, step)) + [period]
    keys = []
    for f in frames:
        pose, shift = poses[f % period]
        loc = shift + Vector((0, 0, (drops[f % period] if drops is not None else 0.0)))
        keys.append((f, (pose, {"hips": loc})))
    old = bpy.data.actions.get(name)
    if old:
        bpy.data.actions.remove(old)
    return rig_hero.key_action(rig, name, keys), frames


def make_clip(rig, name, poses, step):
    rig.data.pose_position = "REST"
    bpy.context.view_layer.update()
    rest_floor = foot_floor(rig)
    rig.data.pose_position = "POSE"
    action, frames = key_clip(rig, name, poses, step)
    rig_hero.pose_at(rig, action, 0)
    drops = np.zeros(len(poses))
    for p in range(len(poses)):
        bpy.context.scene.frame_set(p)
        drops[p] = (rest_floor - foot_floor(rig)) / base.S
    drops = circular_smooth(drops, 1.0)
    print("HIPS DROP (src units) min %.3f max %.3f" % (drops.min(), drops.max()))
    rig.animation_data.action = None
    action, frames = key_clip(rig, name, poses, step, drops)
    print("KEYS", name, len(frames), "frames 0..", frames[-1])
    return action


# =====================================================================================
# 7. Сравнение с видео
# =====================================================================================

def _load(path, crop=None):
    image = bpy.data.images.load(str(path))
    w, h = image.size
    px = np.empty(w * h * 4, dtype=np.float32)
    image.pixels.foreach_get(px)
    bpy.data.images.remove(image)
    px = px.reshape(h, w, 4)
    return px if crop is None else px[:, crop[0]:crop[1]]


def compare_sheet(rig, action, period, frames_dir, out, views=("side", "front"), columns=2, count=6,
                  rig_period=None):
    """По фазам: [видео сбоку | риг сбоку | видео спереди | риг спереди]."""
    import tempfile
    camera = rig_hero.setup_render()
    tmp = Path(tempfile.mkdtemp())
    video_frames = sorted(frames_dir.glob("*.png"))
    tiles = []
    for i in range(count):
        p = round(i * period / count)
        rig_hero.pose_at(rig, action, round(p * (rig_period or period) / period))
        video = video_frames[min(p + period, len(video_frames) - 1)]
        width = _load(video).shape[1] // len(views)
        row = []
        for k, (view, yaw) in enumerate((("side", 90), ("front", 0))):
            if view not in views:
                continue
            j = views.index(view)
            row.append(_load(video, (j * width, (j + 1) * width)))
            shot = rig_hero.shoot(camera, tmp / f"{view}{p}.png", yaw, (width, row[-1].shape[0]), 1.15)
            row.append(_load(shot))
        tiles.append(np.concatenate(row, axis=1)[::2, ::2])
    rows = [np.concatenate(tiles[r:r + columns], axis=1) for r in range(0, len(tiles), columns)]
    sheet = np.concatenate(rows[::-1], axis=0)
    image = bpy.data.images.new("compare", sheet.shape[1], sheet.shape[0], alpha=True)
    image.pixels.foreach_set(sheet.ravel())
    image.filepath_raw = str(out)
    image.file_format = "PNG"
    image.save()
    print("COMPARE", out, "phases", [round(i * period / count) for i in range(count)])


# =====================================================================================

def main():
    args = parse_args()
    base.HERO = base.HEROES[args.hero]
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    low = next(o for o in bpy.data.objects if o.type == "MESH" and o.parent == rig)
    hips_z = (rig.matrix_world @ rig.data.bones["hips"].head_local).z
    base.S = hips_z / base.HERO["spine"][0][2]
    bpy.context.scene.render.fps = base.FPS

    track = json.loads(args.track.read_text())
    video_period, points = cycle_points(track, args.period, args.smooth)
    # Клип — в base.FPS кадров в секунду, видео — в своих: длительность цикла сохраняем.
    period = max(2, round(video_period * base.FPS / track["fps"]))
    points = resample_cycle(points, video_period, period)
    print("VIDEO %.1f fps, cycle %d frames = %.3f s → clip %d frames at %d fps"
          % (track["fps"], video_period, video_period / track["fps"], period, base.FPS))
    spine = base.HERO["spine"]
    unit_src = spine[3][2] - spine[0][2]  # длина корпуса (таз → шея) в единицах исходника
    poses = build_poses(points, period, rig, unit_src, args.sway, args.twist, args.wrist_width)
    fingers = rig_hero.finger_poses(rig)[rig_hero.CLIP_FINGERS.get(args.clip, "relaxed")]
    poses = [({**pose, **fingers}, shift) for pose, shift in poses]
    action = make_clip(rig, args.clip, poses, args.key_step)
    base.export(low, rig, args.out)
    bpy.ops.wm.save_mainfile()
    if args.compare:
        compare_sheet(rig, action, video_period, args.frames_dir, args.compare, rig_period=period)


if __name__ == "__main__":
    main()
