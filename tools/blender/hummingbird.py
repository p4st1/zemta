"""Процедурный колибри и цветок для Godot. Blender 5.0.1, +Y вперёд."""
import argparse
from math import cos, pi, sin, sqrt, tau
from pathlib import Path
import sys

import bpy
from mathutils import Euler, Quaternion, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from rock_star import (
    activate, clear_scene, ellipsoid, export_glb, join, linear_color,
    material, mesh_object, render_preview,
)


UP = Vector((0, 0, 1))
FORWARD = Vector((0, 1, 0))
SIDES = (("L", -1), ("R", 1))
CONTACT_FRAME = 9
FLAP_FRAMES = 4
BODY_CENTER = (0, 0, 1.10)
BEAK_BASE = (0, .185, 1.422)
BEAK_TIP = (0, .635, 1.436)
TAIL_BASE = (0, -.207, .816)
TAIL_ENDS = (
    (-.145, -.405, .575), (-.078, -.406, .533), (0, -.416, .528),
    (.078, -.406, .533), (.145, -.405, .575),
)
WING_ROOT = (.154, -.026, 1.205)
WING_JOINT = (.386, -.091, 1.231)
WING_END = (.651, -.200, 1.241)
BIRD_CLIPS = (("idle", 40), ("fly", 20), ("attack_1", 18), ("attack_2", 18),
              ("cast", 15), ("dash", 9), ("death", 36))
FLOWER_CLIPS = (("bloom", 12), ("idle", 40), ("burst", 10))

EMERALD = linear_color("1FA36B")
GOLD = linear_color("C9A43A")
PINK = linear_color("E0245E")
PINK_LIGHT = linear_color("FF6A8E")
PALE = linear_color("E8E6DC")
GRAPHITE = linear_color("2B3A3A")
TAIL_DARK = linear_color("1E2A28")
TAIL_WHITE = linear_color("F2F2EB")


def smooth(a, b, x):
    t = min(1., max(0., (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def fixed(bone):
    return lambda _co: {bone: 1.}


def mirrored(p, sign):
    return Vector((p[0] * sign, p[1], p[2]))


def grid_faces(rows, columns, *, wrap=False, reverse=False):
    for row in range(rows - 1):
        for k in range(columns if wrap else columns - 1):
            a = row * columns + k
            b = row * columns + (k + 1) % columns
            pair = ((a, b, b + columns), (a, b + columns, a + columns))
            for triangle in pair:
                yield triangle[::-1] if reverse else triangle


def tint_objects(obj, colors):
    attr = obj.data.color_attributes.get("Tint")
    if attr is None:
        attr = obj.data.color_attributes.new(name="Tint", type="FLOAT_COLOR", domain="POINT")
    attr.data.foreach_set("color", [v for color in colors for v in color])


def tinted_material(name, palette, roughness, metallic=0.):
    mat = material(name, palette, roughness, vertex_color=True)
    mat.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = metallic
    return mat


def skin(rig, parts, name):
    """Каждая деталь наследует веса участка, к которому прилегает."""
    for obj, distribute in parts:
        groups = {}
        for vertex in obj.data.vertices:
            weights = [(bone, w) for bone, w in distribute(vertex.co).items() if w > .0001]
            total = sum(w for _, w in weights)
            for bone, weight in weights:
                if bone not in groups:
                    groups[bone] = obj.vertex_groups.new(name=bone)
                groups[bone].add([vertex.index], weight / total, "REPLACE")
    obj = join([part for part, _ in parts], name)
    obj.data.name = name
    obj.parent = rig
    mod = obj.modifiers.new("Wing and body skin", "ARMATURE")
    mod.object = rig
    return obj


def armature(name, specifications):
    data = bpy.data.armatures.new(name)
    rig = bpy.data.objects.new("Rig", data)
    bpy.context.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for bone_name, start, end, parent, deform in specifications:
        bone = data.edit_bones.new(bone_name)
        bone.head, bone.tail = start, end
        bone.use_deform = deform
        if parent:
            bone.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def bird_rig():
    bones = [
        ("root", (0, 0, 0), (0, 0, .19), None, False),
        ("body", BODY_CENTER, (0, 0, 1.29), "root", True),
        ("neck", (0, .056, 1.255), (0, .111, 1.384), "body", True),
        ("head", (0, .111, 1.384), (0, .119, 1.532), "neck", True),
        ("beak", BEAK_BASE, BEAK_TIP, "head", True),
        ("tail", TAIL_BASE, (0, -.350, .650), "body", True),
        ("feet", (0, -.029, .939), (0, .023, .830), "body", True),
        ("beak_tip", BEAK_TIP, (0, .708, 1.439), "beak", False),
        ("head_socket", (0, .087, 1.667), (0, .087, 1.745), "head", False),
        ("feet_socket", (0, .025, .788), (0, .025, .723), "feet", False),
        ("chest_socket", (0, .199, 1.249), (0, .277, 1.258), "neck", False),
    ]
    for side, sign in SIDES:
        root, joint, tip = (mirrored(p, sign) for p in (WING_ROOT, WING_JOINT, WING_END))
        bones.extend((
            (f"wing.{side}", root, joint, "body", True),
            (f"wing_tip.{side}", joint, tip, f"wing.{side}", True),
            (f"wing_blur.{side}", root, joint, f"wing.{side}", False),
        ))
    for i, end in enumerate(TAIL_ENDS):
        bones.append((f"tail_feather.{i}", (end[0] * .18, TAIL_BASE[1], TAIL_BASE[2]),
                      end, "tail", True))
    return armature("Hummingbird skeleton", bones)


def tube(name, rings, mat, *, columns=12, ref=UP, tint=None):
    """Кольца с эллиптическим сечением вдоль пространственной оси."""
    vertices = []
    for i, (p, width, thickness) in enumerate(rings):
        before = Vector(rings[max(i - 1, 0)][0])
        after = Vector(rings[min(i + 1, len(rings) - 1)][0])
        direction = (after - before).normalized()
        normal = ref - direction * direction.dot(ref)
        normal.normalize()
        cross = direction.cross(normal)
        vertices.extend(Vector(p) + cross * (width * cos(k * tau / columns))
                        + normal * (thickness * sin(k * tau / columns)) for k in range(columns))
    faces = list(grid_faces(len(rings), columns, wrap=True))
    faces += [tuple(reversed(range(columns))), tuple(range(len(vertices) - columns, len(vertices)))]
    return mesh_object(name, vertices, faces, mat, tint=tint)


def feather(name, start, end, width, mat, tint, *,
            normal=UP, bend=.015, rows=8, columns=5, rounded=False):
    start, end = Vector(start), Vector(end)
    axis = end - start
    across = axis.cross(normal).normalized()
    normal = across.cross(axis).normalized()
    vertices, shades = [], []
    for i in range(rows):
        t = i / (rows - 1)
        if rounded:
            span = max(.035, sin(pi * t)**.62) * (.79 + .27 * t)
        else:
            span = (sin(pi * t)**.64 * (1.15 - .39 * t) + .035) * (1 - smooth(.84, 1, t) * .70)
        for k in range(columns):
            u = -1 + 2 * k / (columns - 1)
            p = start + axis * t + across * (width * u * span)
            p += normal * sin(pi * t) * (bend + .006 * (1 - u*u))
            vertices.append(p)
            shades.append(tint(t, u))
    obj = mesh_object(name, vertices, list(grid_faces(rows, columns)), mat,
                      recalculate=False)
    tint_objects(obj, shades)
    return obj


def beak_mesh(mat):
    start, end = Vector(BEAK_BASE), Vector(BEAK_TIP)
    # Сплюснутый у основания клюв с очень тонким закруглённым кончиком.
    rings = [(start.lerp(end, t), rad, rad * .75)
             for t, rad in ((0, .031), (.05, .027), (.25, .020), (.60, .013),
                            (.83, .0076), (.97, .0037), (1., .0008))]
    return tube("Beak", rings, mat, columns=14)


def interpolate(profile, t):
    x = t * (len(profile) - 1)
    i = min(len(profile) - 2, int(x))
    return tuple(a + (b - a) * (x - i) for a, b in zip(profile[i], profile[i + 1]))


def plumage_skin(mat):
    """Непрерывное тело с перьевыми контурами в поперечном сечении."""
    profile = (
        (.812, -.206, .023, .029), (.866, -.151, .090, .082),
        (.936, -.078, .146, .135), (1.021, -.030, .170, .178),
        (1.117, .003, .180, .190), (1.209, .022, .162, .178),
        (1.294, .055, .134, .145), (1.365, .078, .126, .135),
        (1.435, .083, .139, .144), (1.499, .067, .125, .120),
        (1.553, .048, .087, .083), (1.586, .037, .031, .041),
        (1.594, .031, .004, .006),
    )
    columns, rows = 56, 38
    vertices, shades = [], []
    for j in range(rows):
        t = j / (rows - 1)
        z, middle, width, depth = interpolate(profile, t)
        for i in range(columns):
            theta = tau * i / columns
            front = sin(theta)
            side = cos(theta)
            detail = sin(17 * theta + z * 37) * cos(z * 48)
            edge = (1 + detail * .015)
            vertices.append((width * side * edge, middle + depth * front * edge, z))
            gold = .69 * smooth(.49, .99, abs(side)) + .16 * smooth(1.43, 1.58, z)
            hue = EMERALD.lerp(GOLD, gold * (1 + .21 * detail))
            bib_cut = .18 + .09 * cos(z * 29)
            bib = smooth(bib_cut, bib_cut + .12, front) * (1 - smooth(1.177, 1.355, z))
            chest = PALE * (.82 + .18 * smooth(.88, 1.12, z))
            pink = smooth(.33, .54, front) * smooth(1.117, 1.246, z) * (1 - smooth(1.356, 1.440, z))
            hue = hue.lerp(chest, bib).lerp(PINK, pink * .94)
            shade = hue * (.90 + .095 * detail + .065 * sin(theta - z * 3))
            shades.append((*shade, 1))
    faces = list(grid_faces(rows, columns, wrap=True))
    faces += [tuple(reversed(range(columns))), tuple(range(len(vertices) - columns, len(vertices)))]
    obj = mesh_object("Aerodynamic body", vertices, faces, mat, recalculate=False)
    tint_objects(obj, shades)
    return obj, profile


def plumage_weights(co):
    head = smooth(1.335, 1.459, co.z)
    torso = 1 - smooth(1.188, 1.329, co.z)
    return {"body": torso, "neck": 1 - torso - head, "head": head}


def throat(profile, mat):
    """Три ряда малиновых перьев вокруг передней части шеи."""
    parts = []
    for row, (lower, upper, count, half_angle) in enumerate((
        (1.182, 1.264, 9, 1.05), (1.236, 1.336, 11, 1.15), (1.310, 1.411, 10, 1.02),
    )):
        for i in range(count):
            angle = pi / 2 + half_angle * (2 * i / (count - 1) - 1)
            center = 1 - abs(2 * i / (count - 1) - 1)
            a, b = lower + (1 - center) * .045, upper + (1 - center) * .011

            def point(z, offset):
                # Та же таблица сечений, поэтому перья прилегают к шее.
                index = next(k for k in range(len(profile) - 1) if profile[k + 1][0] >= z)
                before, after = profile[index:index+2]
                f = (z - before[0]) / (after[0] - before[0])
                middle, width, depth = [x + (y - x) * f for x, y in zip(before[1:], after[1:])]
                return ((width + offset) * cos(angle), middle + (depth + offset) * sin(angle), z)

            def tone(t, u, i=i, row=row):
                gleam = (.12 + (.25 + .15 * ((i + row) % 3)) * smooth(.18, .90, t)) * (1 - .5 * abs(u))
                return (*PINK.lerp(PINK_LIGHT, gleam), 1)

            plume = feather("Gorget scale", point(b, .004), point(a, .007), .019, mat, tone,
                            normal=Vector((cos(angle), sin(angle), .08)), bend=.011, rows=6)
            parts.append((plume, plumage_weights))
    return parts


def eyelids(parts, center, outward, lid_mat):
    side = outward.cross(UP).normalized()
    up = side.cross(outward)
    vertices, closed = [], []
    columns, rows = 15, 6
    for j in range(rows):
        for k in range(columns):
            u = -.99 + 1.98 * k / (columns - 1)
            cap = sqrt(1 - u*u)
            for field, bottom in ((vertices, .74), (closed, -.998)):
                v = cap * (.99 + (bottom - .99) * j / (rows - 1))
                dome = sqrt(max(0, 1 - u*u - v*v))
                field.append(center + side * (.052 * u) + up * (.053 * v)
                             + outward * (.035 * dome + .003))
    obj = mesh_object("Blink eyelid", vertices, list(grid_faces(rows, columns)), lid_mat,
                      recalculate=False)
    parts.append((obj, fixed("head")))
    return {tuple(round(c, 6) for c in p): q for p, q in zip(vertices, closed)}


def eyes(parts, mat_iris, mat_spark, mat_lid, mat_spot):
    blink = {}
    for _, sign in SIDES:
        center = mirrored((.101, .141, 1.458), sign)
        outward = mirrored((.79, .61, .095), sign).normalized()
        eye = ellipsoid("Black bead", center, (.045, .046, .025), mat_iris, normal=outward)
        glint = ellipsoid("Eye highlight", center + outward * .023 + UP * .014 + FORWARD * .012,
                          (.008, .009, .0045), mat_spark, normal=outward, ico=True)
        spot = ellipsoid("White postocular spot", mirrored((.127, .045, 1.463), sign),
                         (.030, .020, .009), mat_spot, normal=mirrored((.97, -.21, .075), sign).normalized())
        parts.extend((detail, fixed("head")) for detail in (eye, glint, spot))
        blink.update(eyelids(parts, center, outward, mat_lid))
    return blink


def tail(parts, mat):
    for i, end in enumerate(TAIL_ENDS):
        start = (end[0] * .18, TAIL_BASE[1], TAIL_BASE[2] + .010 * abs(i - 2))

        def color(t, u, i=i):
            ink = TAIL_DARK.lerp(EMERALD, (1 - smooth(.14, .52, t)) * .39)
            ink *= 1 + .26 * (1 - abs(u))
            if i in (0, 4):
                ink = ink.lerp(TAIL_WHITE, smooth(.79, .84, t))
            return (*ink, 1)

        plume = feather("Tail vane", start, end, .039 - .002 * abs(i - 2), mat, color,
                        normal=Vector((0, -.62, .79)), bend=.013, rows=12, columns=7, rounded=True)
        parts.append((plume, fixed(f"tail_feather.{i}")))


def wing_weights(side):
    def distribute(co):
        tip = smooth(.320, .461, abs(co.x))
        return {f"wing.{side}": 1 - tip, f"wing_tip.{side}": tip}
    return distribute


def underwing(side, sign, mat):
    rows, columns = 15, 8
    vertices, shades = [], []
    for i in range(rows):
        t = i / (rows - 1)
        p = Vector(WING_ROOT).lerp(Vector(WING_END), t)
        p.y += .035 * sin(pi * t)
        chord = (.093 + .108 * sin(pi * t)) * (1 - .91 * smooth(.77, 1, t))
        for k in range(columns):
            u = k / (columns - 1)
            point = p + Vector((0, -chord * u, -.010 * u + .018 * sin(pi * u)))
            vertices.append(mirrored(point, sign))
            hue = EMERALD.lerp(GRAPHITE, smooth(.05, .86, u))
            shades.append((*hue, 1.))
    obj = mesh_object("Wing web beneath feathers", vertices,
                      list(grid_faces(rows, columns, reverse=sign < 0)), mat, recalculate=False)
    tint_objects(obj, shades)
    return obj, wing_weights(side)


def wing(parts, side, sign, primaries, coverts):
    weights = wing_weights(side)
    parts.append(underwing(side, sign, primaries))
    # Перья первого порядка лежат слоями и оставляют читаемый зубчатый край.
    rays = (
        ((.493, -.125, 1.239), (.651, -.200, 1.241), .041),
        ((.452, -.117, 1.243), (.616, -.265, 1.232), .057),
        ((.412, -.105, 1.246), (.567, -.303, 1.228), .059),
        ((.374, -.094, 1.248), (.507, -.333, 1.222), .054),
        ((.331, -.089, 1.249), (.445, -.345, 1.214), .051),
        ((.292, -.077, 1.243), (.383, -.345, 1.205), .048),
        ((.250, -.070, 1.235), (.324, -.334, 1.195), .047),
        ((.213, -.057, 1.226), (.270, -.311, 1.189), .043),
        ((.175, -.048, 1.215), (.215, -.273, 1.181), .036),
    )
    for i, (start, end, width) in enumerate(rays):
        def color(t, u, i=i):
            bronze = .14 * smooth(.57, 1., t) * (1 - abs(u) * .32)
            tone = GRAPHITE.lerp(GOLD, bronze)
            root = .57 * (1 - smooth(.12, .59, t))
            tone = tone.lerp(EMERALD, root) * (.8 + .29 * (1 - abs(u)) + .019 * (i % 3))
            return (*tone, 1)

        plume = feather("Wing primary", mirrored(start, sign), mirrored(end, sign), width,
                        primaries, color, bend=.012, rows=12, columns=7, rounded=True)
        parts.append((plume, weights))

    # Кроющие перья подсвечивают переднюю кромку и начало длинных маховых.
    for row in range(3):
        for i, (start, end, width) in enumerate(rays[:-1]):
            r = Vector(start).lerp(Vector(end), .02 + .13 * row)
            p = Vector(start).lerp(Vector(end), .29 + .16 * row)
            r.z += .033 + .005 * (2 - row)
            p.z += .022 - .004 * row

            def color(t, u, row=row, i=i):
                border = .30 * abs(u)**2 + .49 * smooth(.38, 1, t)
                hue = EMERALD.lerp(GOLD, border * (.66 + .11 * ((i + row) % 4)))
                return (*(hue * (.93 + .07 * (1 - abs(u)))), 1)

            plume = feather("Metallic covert", mirrored(r, sign), mirrored(p, sign),
                            width * .73, coverts, color, rows=7, columns=5, bend=.008)
            parts.append((plume, weights))

    leading = []
    for factor, width, thickness in ((0, .053, .026), (.27, .048, .022), (.59, .032, .015),
                                     (.83, .021, .009), (1., .004, .003)):
        point = Vector(WING_ROOT).lerp(Vector(WING_END), factor)
        point.y += .035 * sin(pi * factor)
        leading.append((mirrored(point, sign), width, thickness))
    shoulder = tube("Leading spar", leading, coverts, columns=18,
                    tint=lambda p: EMERALD.lerp(GOLD, .76 * smooth(.39, .645, abs(p.x))))
    parts.append((shoulder, weights))


def tucked_feet(parts, mat):
    for _, sign in SIDES:
        shin = [((.053 * sign, -.092, .936), .018, .017),
                ((.063 * sign, -.061, .896), .015, .014),
                ((.067 * sign, -.015, .865), .014, .012)]
        toe_bone = fixed("feet")
        parts.append((tube("Tucked tarsus", shin, mat, columns=9, ref=Vector((1, 0, 0))),
                      toe_bone))
        for toe in range(3):
            x = (.055 + .017 * toe) * sign
            path = [((.067 * sign, -.018, .875), .009, .009),
                    ((x, .024, .853), .008, .008),
                    ((x + (toe - 1) * .009 * sign, .050, .873), .004, .004),
                    ((x + (toe - 1) * .010 * sign, .034, .893), .0015, .0015)]
            parts.append((tube("Tiny curled toe", path, mat, columns=7, ref=Vector((1, 0, 0))),
                          toe_bone))


def wing_blur(rig, side, sign, root_mat, trail_mat):
    rows, columns = 8, 41
    origin = Vector(WING_ROOT)
    vertices, shades = [], []
    pale = linear_color("DDEFE8")
    for j in range(rows):
        radial = j / (rows - 1)
        radius = .072 + .497 * radial
        for i in range(columns):
            step = 2 * i / (columns - 1) - 1
            arc = step * (55 * pi / 180)
            p = origin + Vector((radius * cos(arc), -.053 - .279 * radial, radius * sin(arc)))
            vertices.append(mirrored(p, sign))
            fade = smooth(0, .29, radial) * (1 - smooth(.67, 1., radial))
            envelope = fade * (1 - smooth(.56, 1., abs(step)))
            streaks = .36 + .64 * (cos((step + .13) * 5 * pi)**4)
            shades.append((*pale, .32 * envelope * streaks))
    obj = mesh_object(f"WingBlur.{side}", vertices,
                      list(grid_faces(rows, columns, reverse=sign > 0)), root_mat, recalculate=False)
    obj.data.materials.append(trail_mat)
    # Первый участок следа имеет постоянную слабую прозрачность.
    # Godot 4.7 начинает применять цвет вершин со второй поверхности.
    for face in obj.data.polygons[2 * (columns - 1):]:
        face.material_index = 1
    tint_objects(obj, shades)
    obj.parent = rig
    obj.parent_type = "BONE"
    obj.parent_bone = f"wing_blur.{side}"
    bpy.context.view_layer.update()
    obj.matrix_parent_inverse = obj.matrix_world.inverted()
    bpy.context.view_layer.update()
    return obj


def build_bird():
    rig = bird_rig()
    ink = material("Ink beak", "1A1A1A", .34)
    body_mat = tinted_material("Emerald mantle and pale breast", "1FA36B", .43, .22)
    gorget = tinted_material("Crimson gorget", "E0245E", .42, .20)
    flight = tinted_material("Graphite flight feathers", "2B3A3A", .69, .08)
    metallic = tinted_material("Copper-green coverts", "1FA36B", .44, .23)
    tail_mat = tinted_material("Tail feather tint", "1E2A28", .54, .09)
    leg_mat = material("Dark feet", "262727", .68)
    lid_mat = material("Emerald eyelids", "1F8C60", .49)
    eye_mat = material("Black bead gloss", "090E12", .17)
    spark = material("Eye sparkle", "F2F9FF", .28)
    spot = material("White eye spot", "F2F2EB", .62)

    # Первый материал однотонный, остальные цвета вершин сохраняются в GLB.
    bill = beak_mesh(ink)
    tint_objects(bill, [(1., 1., 1., 1.)] * len(bill.data.vertices))
    parts = [(bill, fixed("beak"))]
    body, profile = plumage_skin(body_mat)
    parts.append((body, plumage_weights))
    parts.extend(throat(profile, gorget))
    tail(parts, tail_mat)
    for side, sign in SIDES:
        wing(parts, side, sign, flight, metallic)
    tucked_feet(parts, leg_mat)
    blink = eyes(parts, eye_mat, spark, lid_mat, spot)
    bird = skin(rig, parts, "Hummingbird")
    bird.shape_key_add(name="Basis")
    morph = bird.shape_key_add(name="Blink")
    morph.value = 0.
    for vertex, key in zip(bird.data.vertices, morph.data):
        target = blink.get(tuple(round(c, 6) for c in vertex.co))
        if target is not None:
            key.co = target

    blur_mat = tinted_material("Translucent wing trail", "DDEFE8", .68)
    nodes = blur_mat.node_tree.nodes
    attribute = next(node for node in nodes if node.type == "VERTEX_COLOR")
    blur_mat.node_tree.links.new(attribute.outputs["Alpha"], nodes["Principled BSDF"].inputs["Alpha"])
    blur_mat.surface_render_method = "BLENDED"
    blur_root = material("Wing trail fade-in", "DDEFE8", .68)
    blur_root.node_tree.nodes["Principled BSDF"].inputs["Alpha"].default_value = .035
    blur_root.surface_render_method = "BLENDED"
    trails = [wing_blur(rig, side, sign, blur_root, blur_mat) for side, sign in SIDES]
    return rig, bird, trails


def key_pose(rig, frame, bases, angles, positions, scales):
    for pose in rig.pose.bones:
        name = pose.name
        if not pose.bone.use_deform and name != "root" and not name.startswith("wing_blur."):
            continue
        basis, inverse = bases[name]
        model = angles.get(name, (0, 0, 0))
        rotation = model.to_matrix() if isinstance(model, Quaternion) else Euler(model, "XYZ").to_matrix()
        pose.rotation_mode = "QUATERNION"
        pose.rotation_quaternion = (inverse @ rotation @ basis).to_quaternion()
        pose.location = inverse @ Vector(positions.get(name, (0, 0, 0)))
        amount = scales.get(name, 1.)
        pose.scale = (amount, amount, amount)
        for prop in ("rotation_quaternion", "location", "scale"):
            pose.keyframe_insert(data_path=prop, frame=frame, group=name)


def rest_bases(rig):
    bases = {}
    for pose in rig.pose.bones:
        basis = pose.bone.matrix_local.to_3x3()
        bases[pose.name] = basis, basis.inverted()
    return bases


def begin_clip(rig, name):
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    rig.animation_data_create().action = action


def reset_pose(rig):
    rig.animation_data.action = None
    for bone in rig.pose.bones:
        bone.matrix_basis.identity()
    bpy.context.scene.frame_set(0)


def bird_pose(name, frame, duration):
    t = frame / duration
    cycle = tau * t
    flap = cos(tau * (frame % FLAP_FRAMES) / FLAP_FRAMES)
    twist, pitch, roll, height, thrust = 0., 0., 0., 0., 0.
    neck_pitch, fan, flick = 0., 0., 0.
    flap_strength, tuck, flare, blur = .80, 0., 0., 1.
    head_yaw = .07 * sin(cycle)
    if name == "idle":
        height = .024 * sin(cycle)
        pitch = -.037 + .028 * sin(cycle)
        roll = .035 * cos(cycle)
        head_yaw = .13 * sin(cycle)
        flick = .05 * sin(3 * cycle)
    elif name == "fly":
        height = .035 * sin(2 * cycle)
        pitch = -.436 + .032 * sin(cycle)
        neck_pitch = .21
        head_yaw = -.045 * sin(cycle)
        roll = .07 * sin(cycle)
        flick = -.135 + .045 * sin(2 * cycle)
        flap_strength = .92
        tuck = .12
    elif name.startswith("attack"):
        sign = 1 if name == "attack_1" else -1
        wind = smooth(0, 5, frame) * (1 - smooth(5, CONTACT_FRAME, frame))
        strike = smooth(5, CONTACT_FRAME, frame) * (1 - smooth(10, duration, frame))
        # Контакт обеих атак на кадре 9: туловище и клюв максимально вынесены вперёд.
        thrust = .255 * strike - .119 * wind
        height = -.036 * strike + .042 * wind
        pitch = -.49 * strike + .27 * wind
        neck_pitch = .19 * strike - .14 * wind
        twist = .21 * sign * strike - .17 * sign * wind
        roll = -.14 * sign * wind + .12 * sign * strike
        head_yaw = -.46 * twist
        flick = -.28 * strike + .18 * wind
        flap_strength += .12 * strike
        tuck = .39 * strike
    elif name == "cast":
        burst = sin(pi * smooth(0, 1, t))
        height = .204 * burst
        pitch = .17 * burst
        neck_pitch = -.10 * burst
        fan = .62 * burst
        flare = .19 * burst
        tuck = -.13 * burst
        flick = -.23 * burst
        flap_strength += .20 * burst
    elif name == "dash":
        spear = smooth(0, .30, t) * (1 - smooth(.68, 1, t))
        thrust = .155 * spear
        height = .047 * spear
        pitch = -.84 * spear
        neck_pitch = .06 * spear
        tuck = 1.41 * spear
        flap_strength *= 1 - .86 * spear
        blur = 1 - .80 * spear
        fan = -.49 * spear
        flick = -.20 * spear
    else:
        fall = smooth(.11, .83, t)
        settle = sin(pi * smooth(.67, 1, t)) * (1 - smooth(.80, 1, t))
        height = -.91 * fall + .070 * settle
        thrust = -.24 * fall
        pitch = .63 * fall + .45 * sin(pi * fall)
        roll = 1.62 * fall + .80 * sin(pi * fall)
        twist = -.43 * fall
        neck_pitch = -.17 * fall
        head_yaw = -.16 * fall
        flick = .24 * fall + .20 * sin(frame * 1.35) * (1 - smooth(19, duration, frame)) * fall
        tuck = 1.52 * smooth(0, 11, frame)
        flap_strength *= 1 - smooth(0, 6, frame)
        blur = 1 - smooth(0, 6, frame)

    angles = {
        "body": (pitch, roll, twist), "neck": (neck_pitch, -.22 * roll, -.16 * twist),
        "head": (.023 * sin(cycle), -.12 * roll, head_yaw),
        "tail": (flick, -.30 * roll, .085 * sin(2 * cycle)),
        "feet": (-.15 * pitch, 0, 0),
    }
    positions = {"body": (.018 * sin(cycle), thrust, height)}
    scales = {}
    for i in range(len(TAIL_ENDS)):
        spread = (i - 2) / 2
        angles[f"tail_feather.{i}"] = (.033 * abs(spread) * sin(cycle), 0, spread * fan)
    for side, sign in SIDES:
        cant = -.29 * (1 - smooth(.2, 1.0, tuck))
        angles[f"wing.{side}"] = (cant + .105 * flap, -sign * (flap * flap_strength + flare),
                                 -sign * tuck)
        follower = cos(tau * (frame % FLAP_FRAMES) / FLAP_FRAMES - .68)
        angles[f"wing_tip.{side}"] = (.08 * flap_strength * follower,
                                     -sign * .38 * follower * flap_strength,
                                     -.16 * sign * tuck)
        # След остаётся в плоскости взмаха, хотя маховое перо пересекает её.
        angles[f"wing_blur.{side}"] = (-cant, sign * .93 * (flap * flap_strength + flare), 0)
        scales[f"wing_blur.{side}"] = blur
    return angles, positions, scales


def land_on_ground(rig, bird, bases, last_frame):
    scene = bpy.context.scene
    for frame in range(16, last_frame + 1):
        scene.frame_set(frame)
        sample = bird.evaluated_get(bpy.context.evaluated_depsgraph_get())
        ground = min(vertex.co.z for vertex in sample.data.vertices)
        settled = smooth(22, 32, frame)
        correction = max(0, -ground) - max(0, ground) * settled
        body = rig.pose.bones["body"]
        body.location += bases["body"][1] @ Vector((0, 0, correction))
        body.keyframe_insert(data_path="location", frame=frame, group="body")


def animate_bird(rig, bird):
    bases = rest_bases(rig)
    for name, duration in BIRD_CLIPS:
        begin_clip(rig, name)
        for frame in range(duration + 1):
            # Точная склейка фаз и всех костей в циклических клипах.
            sample = 0 if frame == duration and name in {"idle", "fly"} else frame
            key_pose(rig, frame, bases, *bird_pose(name, sample, duration))
        if name == "death":
            land_on_ground(rig, bird, bases, duration)
    reset_pose(rig)


def flower_rig():
    bones = [
        ("root", (0, 0, 0), (0, 0, .08), None, False),
        ("stem", (0, 0, 0), (.014, .009, .375), "root", True),
        ("bud", (.014, .009, .375), (.014, .009, .456), "stem", True),
    ]
    for i in range(6):
        radial = Vector((cos(i * tau / 6), sin(i * tau / 6), 0))
        start = Vector((.014, .009, .387)) + radial * .019
        bones.append((f"petal.{i}", start, start + radial * .167 + UP * .027, "stem", True))
    return armature("Flower skeleton", bones)


def flower_tint(obj, color_mask):
    # COLOR_0.rgb показывает материал, COLOR_0.a — бинарная маска перекраски.
    tint_objects(obj, [(*color_mask[0], color_mask[1])] * len(obj.data.vertices))


def build_flower():
    rig = flower_rig()
    gold_mat = material("Pollen heart", "F5C842", .62)
    pollen = material("Pollen grains", "FFDB6B", .59)
    green = material("Stem and calyx", "537F44", .72)
    leaf_mat = tinted_material("Leaves", "5C9B55", .68, .01)
    petal_mat = tinted_material("Petals", "FFFFFF", .52)
    white, pink = map(linear_color, ("FFFFFF", "F07AA8"))
    parts = []

    center = ellipsoid("Golden disk", (.014, .009, .399), (.068, .068, .048), gold_mat, normal=UP)
    flower_tint(center, ((1, 1, 1), 0))
    parts.append((center, fixed("bud")))

    stem = tube("Short stem", (((0, 0, .001), .019, .019), ((-.010, 0, .08), .018, .018),
                   ((-.016, -.010, .153), .015, .015), ((-.001, -.003, .26), .016, .016),
                   ((.014, .009, .343), .017, .017), ((.014, .009, .393), .021, .021)),
                green, columns=12, ref=FORWARD)
    flower_tint(stem, ((1, 1, 1), 0))
    parts.append((stem, fixed("stem")))

    calyx = ellipsoid("Calyx", (.014, .009, .371), (.060, .058, .042), green, normal=UP, ico=True)
    flower_tint(calyx, ((1, 1, 1), 0))
    parts.append((calyx, fixed("bud")))
    for endpoint in ((.172, -.039, .077), (-.158, .055, .061)):
        dark, light = map(linear_color, ("43733F", "8CB36D"))

        def leaf_tint(t, u):
            vein = (1 - abs(u))**6
            return (*dark.lerp(light, .27 * t + .63 * vein), 0)

        leaf = feather("Basal leaf", (0, 0, .090), endpoint, .044, leaf_mat, leaf_tint,
                       rows=8, columns=5, bend=.023)
        parts.append((leaf, fixed("stem")))

    for i in range(6):
        radial = Vector((cos(i * tau / 6), sin(i * tau / 6), 0))
        origin = Vector((.014, .009, .387))
        start = origin + radial * .017
        end = origin + radial * .200 + UP * (.026 + .007 * (i % 2))

        def petal_tint(t, u):
            tip = .94 * smooth(.33, .95, t) + .06 * abs(u)
            return (*white.lerp(pink, tip), 1)

        petal = feather("Open petal", start, end, .057, petal_mat, petal_tint,
                        rows=10, columns=6, bend=.023, rounded=True)
        parts.append((petal, fixed(f"petal.{i}")))
        grain = ellipsoid("Pollen grain", origin + radial * .046 + UP * .052,
                          (.014, .012, .012), pollen, normal=UP, ico=True)
        flower_tint(grain, ((1, 1, 1), 0))
        parts.append((grain, fixed("bud")))
    return rig, skin(rig, parts, "Flower")


def flower_pose(name, frame, duration):
    t = frame / duration
    cycle = tau * t
    angles, positions, scales = {}, {}, {}
    if name == "bloom":
        scales["stem"] = smooth(0, .84, t)
        open_amount = smooth(.19, .97, t)
    elif name == "idle":
        angles["stem"] = (.036 * sin(cycle), .057 * cos(cycle), .025 * sin(cycle))
        open_amount = .99 + .03 * sin(cycle)
    else:
        open_amount = 1.
        scales["bud"] = 1 - smooth(0, .82, t)
        scales["stem"] = 1 - .32 * smooth(.69, 1., t)
    for i in range(6):
        key = f"petal.{i}"
        radial = Vector((cos(tau * i / 6), sin(tau * i / 6), 0))
        lift = (1 - open_amount) * 1.33
        if name == "burst":
            blast = smooth(0, 1, t)
            positions[key] = radial * (.34 * blast) + UP * (.14 * sin(pi * t) + .050 * blast)
            angles[key] = Quaternion(radial.cross(UP), (1.42 + .17 * (i % 3)) * blast)
            scales[key] = 1 - smooth(.40, 1., t)
        else:
            flutter = .039 * sin(cycle + i * .73) if name == "idle" else 0
            angles[key] = Quaternion(radial.cross(UP), lift + flutter)
    return angles, positions, scales


def animate_flower(rig):
    bases = rest_bases(rig)
    for name, duration in FLOWER_CLIPS:
        begin_clip(rig, name)
        for frame in range(duration + 1):
            sample = 0 if name == "idle" and frame == duration else frame
            key_pose(rig, frame, bases, *flower_pose(name, sample, duration))
    reset_pose(rig)


def portrait(path, rig):
    def frame_bird(scene):
        camera = scene.camera
        camera.location = (-1.57, 3.40, 2.64)
        camera.rotation_euler = (Vector((0, -.015, 1.106)) - camera.location).to_track_quat("-Z", "Y").to_euler()
        camera.data.lens = 82

    handlers = bpy.app.handlers.render_init
    handlers.append(frame_bird)
    try:
        render_preview(path, rig)
    finally:
        handlers.remove(frame_bird)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="Путь к hummingbird.glb")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    out = args.out.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    clear_scene()
    rig, bird, trails = build_bird()
    animate_bird(rig, bird)
    export_glb(out, [rig, bird, *trails], animated=True)
    bird.data.shape_keys.key_blocks["Blink"].value = 0
    portrait(out.with_name("preview.png"), rig)

    clear_scene()
    # Fake user нужен для экспорта actions, но переживает очистку сцены.
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)
    rig, flower = build_flower()
    animate_flower(rig)
    export_glb(out.with_name("flower.glb"), [rig, flower], animated=True)


if __name__ == "__main__":
    main()
