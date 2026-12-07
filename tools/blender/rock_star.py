"""Сборка The Rock Star и его валуна в Blender 5.0.1. Лицо направлено вдоль +Y."""
import argparse
from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path
import random
import sys

import bmesh
import bpy
from mathutils import Euler, Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree


CENTER = Vector((0, 0, 1.05))
UP = Vector((0, 0, 1))
FRONT = Vector((0, 1, 0))
SKIN = "DB5433"
TIP = "FF9E57"
FOLD = "B3381F"
MOSS = "61703A"
CLOTH = "4DA345"
# Координаты X/Z и поправка глубины по контуру. Две опоры касаются пола.
HALF_OUTLINE = (
    (0.00, 2.00, .62), (.14, 1.95, .63), (.23, 1.76, .78),
    (.29, 1.55, .91), (.39, 1.48, .98), (.58, 1.51, 1.00),
    (.76, 1.45, .90), (.89, 1.31, .75), (.95, 1.14, .58),
    (.90, 1.04, .63), (.77, 1.01, .78), (.57, 1.01, .90),
    (.46, .94, 1.00), (.47, .77, 1.00), (.56, .55, .92),
    (.57, .33, .77), (.53, .13, .70), (.46, .025, .57),
    (.34, .008, .62), (.23, .046, .73), (.17, .18, .83),
    (.12, .39, .87), (.075, .55, .92), (0.00, .595, .95),
)


def linear_color(hexadecimal):
    rgb = [int(hexadecimal[i:i+2], 16) / 255 for i in (0, 2, 4)]
    return Vector([c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in rgb])


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def activate(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.scene.render.fps = 30
    noise.seed_set(37)


def material(name, color, roughness, vertex_color=False):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*linear_color(color), 1)
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Roughness"].default_value = roughness
    if vertex_color:
        attribute = mat.node_tree.nodes.new("ShaderNodeVertexColor")
        attribute.layer_name = "Tint"
        mat.node_tree.links.new(attribute.outputs["Color"], shader.inputs["Base Color"])
    return mat


def mesh_object(name, vertices, faces, mat, *, soft=True, tint=None, recalculate=True):
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices, [], faces)
    data.update()
    if recalculate:
        bm = bmesh.new()
        bm.from_mesh(data)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(data)
        bm.free()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    data.materials.append(mat)
    for polygon in data.polygons:
        polygon.use_smooth = soft
    if tint:
        colors = data.color_attributes.new(name="Tint", type="FLOAT_COLOR", domain="POINT")
        for vertex, item in zip(data.vertices, colors.data):
            item.color = (*tint(vertex.co), 1)
    return obj


def ellipsoid(name, center, sizes, mat, *, normal=FRONT, ico=False):
    rotation = UP.rotation_difference(normal)

    def point(direction):
        local = Vector([value * scale for value, scale in zip(direction, sizes)])
        return Vector(center) + rotation @ local

    if ico:
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=1)
        obj = bpy.context.object
        obj.name = name
        for vertex in obj.data.vertices:
            vertex.co = point(vertex.co)
        obj.data.materials.append(mat)
        for polygon in obj.data.polygons:
            polygon.use_smooth = True
        return obj

    # Порядок треугольников и диагоналей глаз задан явно.
    sides, rings = 12, 8
    vertices = [point(UP)]
    for j in range(1, rings):
        theta = pi * j / rings
        for k in range(sides):
            phi = tau * k / sides
            vertices.append(point((sin(theta) * cos(phi), sin(theta) * sin(phi), cos(theta))))
    vertices.append(point(-UP))
    faces = [(0, 1 + k, 1 + (k + 1) % sides) for k in range(sides)]
    for j in range(rings - 2):
        for k in range(sides):
            a = 1 + sides * j + k
            b = 1 + sides * j + (k + 1) % sides
            faces.extend(((a, a + sides, b + sides), (a, b + sides, b)))
    start = len(vertices) - sides - 1
    faces.extend((len(vertices) - 1, start + (k + 1) % sides, start + k) for k in range(sides))
    return mesh_object(name, vertices, faces, mat, recalculate=False)


def tube(name, path, radii, mat, sides=8):
    vertices = []
    for i, (point, radius) in enumerate(zip(path, radii)):
        tangent = (path[min(i + 1, len(path) - 1)] - path[max(0, i - 1)]).normalized()
        across = tangent.cross(FRONT).normalized()
        depth = across.cross(tangent)
        vertices.extend(point + radius * (cos(k * tau / sides) * across
                         + sin(k * tau / sides) * depth) for k in range(sides))
    faces = [tuple(reversed(range(sides)))]
    for i in range(len(path) - 1):
        for k in range(sides):
            a, b = i * sides + k, i * sides + (k + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(range(len(vertices) - sides, len(vertices))))
    return mesh_object(name, vertices, faces, mat)


def join(parts, name):
    activate(parts[0])
    domain = parts[0].data.color_attributes["Tint"].domain
    for part in parts:
        colors = part.data.color_attributes
        if "Tint" not in colors:
            # В glTF цвет вершины умножается на цвет материала даже у декора.
            tint = colors.new(name="Tint", type="FLOAT_COLOR", domain=domain)
            tint.data.foreach_set("color", [1.0] * (4 * len(tint.data)))
        part.select_set(True)
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    return obj


def outline():
    points = [Vector(p) for p in HALF_OUTLINE]
    points.extend(Vector((-x, z, depth)) for x, z, depth in reversed(HALF_OUTLINE[1:-1]))
    for i, (a, b) in enumerate(zip(points, points[1:] + points[:1])):
        m = (b - points[i - 1]) / 2
        n = (points[(i + 2) % len(points)] - a) / 2
        t = .5
        yield a
        yield ((2*t**3 - 3*t*t + 1) * a + (t**3 - 2*t*t + t) * m
               + (-2*t**3 + 3*t*t) * b + (t**3 - t*t) * n)


def skin_mesh(mat):
    perimeter = list(outline())
    sides = len(perimeter)
    rings = 23
    vertices = [CENTER + FRONT * .304]
    for i in range(1, rings + 1):
        angle = pi * i / (rings + 1)
        radius = sin(angle)
        for x, z, depth in perimeter:
            px = radius * x
            pz = CENTER.z + radius * (z - CENTER.z)
            py = .304 * cos(angle) * (1 + (depth - 1) * radius**2)
            # Широкие скулы и тяжёлая надглазничная дуга.
            if py > 0:
                py += .038 * exp(-((abs(px) - .26) / .16)**2 - ((pz - 1.27) / .11)**2) * cos(angle)
                py += .018 * exp(-(px / .22)**2 - ((pz - 1.50) / .13)**2) * cos(angle)
            vertices.append((px, py, max(0, pz - .006)))
    vertices.append(CENTER - FRONT * .304)
    faces = [(0, 1 + k, 1 + (k + 1) % sides) for k in range(sides)]
    for row in range(rings - 1):
        for k in range(sides):
            a = 1 + row * sides + k
            b = 1 + row * sides + (k + 1) % sides
            faces.append((a, a + sides, b + sides, b))
    start = len(vertices) - sides - 1
    faces.extend((len(vertices) - 1, start + (k + 1) % sides, start + k) for k in range(sides))
    base, tip, fold, moss = map(linear_color, (SKIN, TIP, FOLD, MOSS))

    def tint(p):
        coarse = noise.noise_vector(p * 7.0)[0]
        pores = noise.noise_vector(p * 31.0)[1]
        reach = max(abs(p.x) * .99, (p.z - 1.13) / .9, (.99 - p.z) * .91)
        color = base.lerp(tip, smooth(.18, .96, reach + coarse * .11))
        color = color.lerp(fold, smooth(.09, .67, -coarse) * .48 + smooth(.03, .07, -p.y) * .08)
        for x, y, z, radius in ((.49, .08, 1.44, .145), (-.34, -.22, 1.44, .21),
                                 (.27, -.24, 1.11, .16), (.68, -.15, 1.24, .12)):
            distance = (p - Vector((x, y, z))).length / radius
            color = color.lerp(moss, smooth(0, .30, 1.12 - distance + coarse * .62) * .93)
        return color * (1 + coarse * .10 + pores * .08)

    return mesh_object("Skin", vertices, faces, mat, tint=tint)


def surface(obj):
    polygon_vertices = [list(p.vertices) for p in obj.data.polygons]
    return BVHTree.FromPolygons([v.co.copy() for v in obj.data.vertices], polygon_vertices)


def at_face(tree, x, z, *, back=False, lift=0):
    direction = FRONT if back else -FRONT
    hit, normal, _, _ = tree.ray_cast(Vector((x, 0, z)) - 2 * direction, direction)
    if hit is None:
        raise ValueError(f"Деталь вне поверхности: X={x}, Z={z}")
    return hit + normal * lift, normal


def clip_z(poly, limit, keep_above):
    result = []
    for (a, na), (b, nb) in zip(poly, poly[1:] + poly[:1]):
        first = (a.z >= limit) == keep_above
        second = (b.z >= limit) == keep_above
        if first:
            result.append((a, na))
        if first != second:
            t = (limit - a.z) / (b.z - a.z)
            result.append((a.lerp(b, t), na.lerp(nb, t).normalized()))
    return result


def shorts_mesh(skin, mat):
    vertices, faces, indices = [], [], {}
    for polygon in skin.data.polygons:
        band = [(skin.data.vertices[i].co, skin.data.vertices[i].normal) for i in polygon.vertices]
        band = clip_z(clip_z(band, .455, True), .945, False)
        if len(band) < 3:
            continue
        face = []
        for point, normal in band:
            seam = max(1 - smooth(0, .028, abs(point.z - z)) for z in (.466, .916, .931))
            co = point + normal * (.011 + .010 * seam)
            key = tuple(round(axis, 6) for axis in co)
            if key not in indices:
                indices[key] = len(vertices)
                vertices.append(co)
            face.append(indices[key])
        faces.append(face)
    green, piping = map(linear_color, (CLOTH, "306E36"))

    def tint(p):
        trim = max(1 - smooth(.009, .025, abs(p.z - z)) for z in (.461, .929))
        wrinkle = noise.noise_vector(Vector((p.x * 23, p.y * 11, p.z * 62)))[0]
        return green.lerp(piping, trim * .90) * (1 + wrinkle * .22)

    return mesh_object("Board shorts", vertices, faces, mat, tint=tint)


def flower(parts, tree, x, z, petals, pollen, radius, back=False):
    center, normal = at_face(tree, x, z, back=back, lift=.016)
    across = normal.cross(UP).normalized()
    up = across.cross(normal)
    for k in range(4):
        angle = k * pi / 2 + .30
        point = center + radius * (cos(angle) * across + sin(angle) * up) * .59
        parts.append(ellipsoid("Petal", point, (radius * .52, radius * .59, .011), petals,
                               normal=normal, ico=True))
    parts.append(ellipsoid("Pollen", center + normal * .009,
                           (radius * .37, radius * .37, .013), pollen, normal=normal, ico=True))


def shell(name, center, normal, radius, mat, dark):
    rotation = UP.rotation_difference(normal)
    ends, vertices = 20, []
    for fraction, height in ((1.0, .0), (.88, .22), (.59, .53), (.35, .63), (.23, .38)):
        for k in range(ends):
            angle = tau * k / ends
            ridge = 1.11 if k % 2 == 0 else .91
            co = Vector((cos(angle) * fraction * radius * ridge,
                         sin(angle) * fraction * radius * ridge, height * radius))
            vertices.append(center + rotation @ co)
    faces = [(j * ends + k, j * ends + (k + 1) % ends, (j + 1) * ends + (k + 1) % ends,
              (j + 1) * ends + k) for j in range(4) for k in range(ends)]
    faces.append(tuple(range(4 * ends, 5 * ends)))
    obj = mesh_object(name, vertices, faces, mat, soft=False)
    obj.data.materials.append(dark)
    for polygon in obj.data.polygons[3 * ends:]:
        polygon.material_index = 1
    return obj


def make_face(parts, tree):
    white = material("Ivory sclera", "FFF1D5", .28)
    iris = material("Garnet iris", "8C2933", .32)
    pupil = material("Pupil", "241318", .24)
    lid = material("Coral eyelids", SKIN, .6)
    brow = material("Heavy brow", "B8331F", .63)
    crease = material("Coral creases", FOLD, .67)
    mouth = material("Scowl", "642026", .58)
    blink = {}
    for side in (-1, 1):
        x, z = side * .151, 1.36
        surface_co, _ = at_face(tree, x, z)
        y = surface_co.y - .005
        parts.append(ellipsoid("Sclera", (x, y, z), (.117, .062, .05), white, normal=UP))
        look = x - side * .021
        parts.append(ellipsoid("Iris", (look, y + .054, z - .008),
                               (.036, .015, .034), iris, normal=UP))
        parts.append(ellipsoid("Pupil", (look, y + .066, z - .008),
                               (.016, .009, .023), pupil, normal=UP))

        # Крышка века растягивается по поверхности глаза при моргании.
        vertices, closed, faces = [], [], []
        columns, rows = 13, 5
        for row in range(rows):
            t = row / (rows - 1)
            for column in range(columns):
                u = -.99 + 1.98 * column / (columns - 1)
                cap = sqrt(1 - u*u)
                for coords, bottom in ((vertices, .34), (closed, -.98)):
                    v = cap * (.99 * (1 - t) + bottom * t)
                    coords.append(Vector((x + .120 * u, y + .088 * sqrt(max(0, 1 - u*u - v*v)),
                                          z + .064 * v)))
        for j in range(rows - 1):
            for i in range(columns - 1):
                k = j * columns + i
                faces.append((k, k + 1, k + 1 + columns, k + columns))
        parts.append(mesh_object("Blink lid", vertices, faces, lid))
        blink.update({tuple(round(c, 6) for c in p): q for p, q in zip(vertices, closed)})

        # Внутренний край нависает ниже внешнего. Складки идут по форме кожи.
        offsets = ((.044, 1.402), (.081, 1.418), (.15, 1.447), (.22, 1.473),
                   (.27, 1.470), (.30, 1.447))
        path = [at_face(tree, side * dx, height, lift=lift)[0]
                for (dx, height), lift in zip(offsets, (.016, .041, .066, .053, .023, .004))]
        parts.append(tube("Brow ridge", path, (.014, .039, .048, .042, .027, .008), brow))
        path = [at_face(tree, side * dx, height, lift=.005)[0]
                for dx, height in ((.22, 1.30), (.265, 1.298), (.308, 1.32), (.332, 1.35))]
        parts.append(tube("Cheek crease", path, (.002, .010, .013, .003), crease))
    scowl = [at_face(tree, x, z, lift=.004)[0] for x, z in
             ((-.181, 1.10), (-.15, 1.135), (-.09, 1.160), (-.03, 1.171), (.045, 1.168),
              (.103, 1.156), (.157, 1.13), (.182, 1.093))]
    parts.append(tube("Downturned mouth", scowl, (.006, .016, .020, .018, .020, .021, .016, .005), mouth))
    lower = [at_face(tree, x, z, lift=.007)[0] for x, z in
             ((-.118, 1.115), (-.07, 1.119), (0, 1.124), (.08, 1.115), (.123, 1.106))]
    parts.append(tube("Lower lip", lower, (.003, .012, .018, .013, .003), lid))
    return blink


def adorn_skin(parts, tree):
    rng = random.Random(37)
    studs = material("Ivory coral nodules", "FFCC8C", .59)
    for side in (-1, 1):
        for row in (-1, 1):
            for i, (x, z) in enumerate(((.40, 1.29), (.51, 1.30), (.62, 1.30),
                                         (.73, 1.28), (.82, 1.23), (.87, 1.18))):
                dz = row * (.074 - i * .008) + rng.uniform(-.011, .011)
                p, n = at_face(tree, side * x, z + dz, lift=-.004)
                size = .037 - i * .0035
                parts.append(ellipsoid("Arm nodule", p, (size, size * .82, size * .73), studs,
                                       normal=n, ico=True))
        for i, (x, z) in enumerate(((.155, 1.61), (.139, 1.71), (.104, 1.82), (.068, 1.90),
                                     (.356, .37), (.443, .33), (.347, .25), (.426, .22), (.368, .14))):
            p, n = at_face(tree, side * x, z, lift=-.003)
            size = .033 - (i if i < 4 else (i-4) * .66) * .004
            parts.append(ellipsoid("Ray nodule", p, (size, size * .86, size * .70), studs, normal=n, ico=True))
        for x, z in ((.60, 1.28), (.73, 1.27), (.14, 1.68), (.39, .27), (.34, 1.13)):
            p, n = at_face(tree, side * x, z, back=True)
            parts.append(ellipsoid("Back nodule", p, (.029, .028, .019), studs, normal=n, ico=True))

    shell_mat = material("Limpet ivory", "E6CE9F", .72)
    shell_dark = material("Limpet opening", "694D3C", .85)
    for x, z, back, size in ((.57, 1.41, False, .072), (-.34, 1.41, True, .092)):
        p, n = at_face(tree, x, z, back=back, lift=-.003)
        parts.append(shell("Hitchhiking limpet", p, n, size, shell_mat, shell_dark))


def build_star():
    skin = skin_mesh(material("Coral • vertex tint", SKIN, .62, vertex_color=True))
    rig = build_rig(skin)
    shorts = shorts_mesh(skin, material("Board shorts • vertex tint", CLOTH, .84, vertex_color=True))
    parts = [skin, shorts]
    shorts_surface = surface(shorts)
    flower_colors = [material(name, color, .68) for name, color in
                     (("Marigold", "FFDA57"), ("Seafoam", "FFF4D8"), ("Pink petals", "F68DB4"))]
    for i, (x, z, back, radius) in enumerate((
        (-.37, .77, False, .055), (-.19, .84, False, .055), (.038, .755, False, .071),
        (.29, .83, False, .058), (.362, .59, False, .067), (-.30, .56, False, .061),
        (-.39, .65, True, .06), (-.20, .84, True, .06), (.02, .72, True, .067),
        (.24, .82, True, .056), (.35, .57, True, .065),
    )):
        flower(parts, shorts_surface, x, z, flower_colors[(i + 1) % 3],
               flower_colors[0], radius, back)
    skin_surface = surface(skin)
    adorn_skin(parts, skin_surface)
    blink = make_face(parts, skin_surface)
    skin_vertex_count = len(skin.data.vertices)
    obj = join(parts, "Starfish")
    obj.shape_key_add(name="Basis")
    morph = obj.shape_key_add(name="Blink")
    morph.value = 0
    for vertex, key in zip(obj.data.vertices, morph.data):
        target = blink.get(tuple(round(c, 6) for c in vertex.co))
        if target is not None:
            key.co = target
    refine_weights(obj, rig, skin_vertex_count)
    return obj, rig


def build_rig(skin):
    data = bpy.data.armatures.new("Starfish skeleton")
    rig = bpy.data.objects.new("Rig", data)
    bpy.context.collection.objects.link(rig)
    activate(rig)
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, start, end, parent=None, deform=True):
        edit = data.edit_bones.new(name)
        edit.head, edit.tail = start, end
        edit.use_deform = deform
        if parent:
            edit.parent = data.edit_bones[parent]
        return edit

    bone("root", (0, 0, 0), (0, 0, .28), deform=False)
    bone("body", CENTER, (0, 0, 1.46), "root")
    bone("head", (0, 0, 1.47), (0, 0, 1.74), "body")
    bone("head_tip", (0, 0, 1.74), (0, 0, 2.0), "head")
    bone("brain_socket", (0, 0, 2.13), (0, 0, 2.31), "head_tip", deform=False)
    for side, sign in (("L", -1), ("R", 1)):
        shoulder = (.34 * sign, 0, 1.21)
        elbow = (.64 * sign, 0, 1.27)
        arm_end = (.92 * sign, 0, 1.15)
        hip = (.22 * sign, 0, .83)
        knee = (.36 * sign, 0, .43)
        foot = (.39 * sign, .04, .08)
        bone(f"arm.{side}", shoulder, elbow, "body")
        bone(f"arm_tip.{side}", elbow, arm_end, f"arm.{side}")
        bone(f"leg.{side}", hip, knee, "body")
        bone(f"leg_tip.{side}", knee, foot, f"leg.{side}")
    bpy.ops.object.mode_set(mode="OBJECT")

    # Считаем веса только для замкнутой кожи. Накладки и ракушки пересекают её.
    activate(skin)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    return rig


def refine_weights(star, rig, skin_vertex_count):
    # Сохраняем часть автоматического перехода на лучах. Для одежды и
    # подвижных накладок используем общие веса в координатах поверхности.
    source = star.data.vertices[:skin_vertex_count]
    nearby = KDTree(skin_vertex_count)
    automatic = []
    for vertex in source:
        nearby.insert(vertex.co, vertex.index)
        automatic.append({star.vertex_groups[g.group].name: g.weight for g in vertex.groups})
    nearby.balance()
    groups = {b.name: star.vertex_groups[b.name] for b in rig.data.bones if b.use_deform}
    for group in groups.values():
        group.remove(range(len(star.data.vertices)))
    for vertex in star.data.vertices:
        x, _, z = vertex.co
        side = "R" if x >= 0 else "L"
        head = smooth(1.47, 1.70, z) * (1 - smooth(.23, .38, abs(x)))
        arm = smooth(.31, .54, abs(x)) * smooth(.93, 1.10, z)
        leg = 1 - smooth(.54, .86, z)
        arm_tip = smooth(.52, .78, abs(x))
        leg_tip = 1 - smooth(.26, .55, z)
        head_tip = smooth(1.64, 1.91, z)
        weights = {"body": 1 - head - arm - leg, "head": head * (1 - head_tip), "head_tip": head * head_tip,
                   f"arm.{side}": arm * (1 - arm_tip), f"arm_tip.{side}": arm * arm_tip,
                   f"leg.{side}": leg * (1 - leg_tip), f"leg_tip.{side}": leg * leg_tip}
        blend = .20 * smooth(.97, 1.17, z)
        if blend > 0:
            samples = [(automatic[index], 1 / max(.012, distance))
                       for _, index, distance in nearby.find_n(vertex.co, 4)]
            for name, value in weights.items():
                sample = sum(weight.get(name, 0) * factor for weight, factor in samples)
                if value > .001:
                    weights[name] = (1 - blend) * value + blend * sample / sum(f for _, f in samples)
        active = sorted(((value, name) for name, value in weights.items() if value > .0001),
                        reverse=True)[:4]
        total = sum(value for value, _ in active)
        for value, name in active:
            groups[name].add([vertex.index], value / total, "REPLACE")



def animate(rig):
    scene = bpy.context.scene
    export_frames = {"idle": 60, "walk": 21, "attack_right": 27, "attack_left": 27,
                     "roll": 15, "hide": 9, "death": 30}
    rest = {p.name: p.bone.matrix_local.to_3x3() for p in rig.pose.bones}
    inverse_rest = {name: basis.inverted() for name, basis in rest.items()}
    for action_name, frames in export_frames.items():
        action = bpy.data.actions.new(action_name)
        action.use_fake_user = True
        rig.animation_data_create().action = action
        for frame in range(frames + 1):
            t = frame / frames
            wave = sin(tau * t)
            swing = cos(tau * t)
            angle, offset, scale = {}, {}, {}
            if action_name == "idle":
                offset["body"] = (0, 0, .018 * (1 - swing))
                scale["body"] = (1 + .014 * wave, 1 + .020 * wave, 1 + .018 * wave)
                angle["head"] = (.036 * wave, .058 * wave, .015 * swing)
                angle["head_tip"] = (-.021 * wave, .031 * swing, 0)
                for side, sign in (("L", -1), ("R", 1)):
                    angle[f"arm.{side}"] = (0, sign * .053 * wave, sign * .034 * swing)
                    angle[f"arm_tip.{side}"] = (0, sign * .044 * swing, 0)
            elif action_name == "walk":
                offset["body"] = (.044 * wave, .015, .062 * abs(wave))
                angle["body"] = (-.11, -.12 * wave, .157 * wave)
                angle["head"] = (.05, .07 * wave, -.095 * wave)
                angle["head_tip"] = (.03 * swing, -.028 * wave, 0)
                for side, sign in (("L", -1), ("R", 1)):
                    lift = max(0, sign * wave)
                    angle[f"leg.{side}"] = (.61 * sign * swing, sign * .071, 0)
                    angle[f"leg_tip.{side}"] = (-.32 * lift - .11 * sign * swing, 0, 0)
                    angle[f"arm.{side}"] = (.07 * sign * swing, .08 * sign, -.50 * swing)
                    angle[f"arm_tip.{side}"] = (0, .071 * sign * wave, -.21 * swing)
            elif action_name.startswith("attack"):
                sign = 1 if action_name == "attack_right" else -1
                side = "R" if sign == 1 else "L"
                other = "L" if sign == 1 else "R"
                if frame <= 7:
                    strike = -.59 * smooth(0, 7, frame)
                elif frame <= 12:  # Контакт ровно на 0.4 с.
                    strike = -.59 + 1.59 * smooth(7, 12, frame)
                else:
                    strike = 1 - smooth(13, frames, frame)
                angle["body"] = (-.24 * strike, -.09 * sign * strike, .54 * sign * strike)
                offset["body"] = (-.045 * sign * strike, .17 * strike, -.046 * abs(strike))
                angle["head"] = (.13 * strike, .06 * sign * strike, -.37 * sign * strike)
                angle[f"arm.{side}"] = (.10 * strike, -.19 * sign * strike, 1.09 * sign * strike)
                angle[f"arm_tip.{side}"] = (.14 * strike, .27 * sign * min(0, strike), .32 * sign * strike)
                angle[f"arm.{other}"] = (0, -.18 * sign * strike, .25 * sign * strike)
                angle[f"leg.{side}"] = (.29 * strike, 0, -.07 * sign * strike)
                angle[f"leg.{other}"] = (-.13 * strike, 0, .07 * sign * strike)
            elif action_name == "roll":
                offset["body"] = (.042 * wave, 0, .04 * (1 + swing))
                angle["body"] = (-.13, -.15 * wave, .10 * swing)
                angle["head"] = (.06 * swing, .19 * wave, -.04 * swing)
                for side, sign in (("L", -1), ("R", 1)):
                    angle[f"arm.{side}"] = (-.13, -sign * (.98 + .16 * sign * wave), .12 * sign)
                    angle[f"arm_tip.{side}"] = (0, sign * (.25 + .15 * swing), .09 * sign)
                    angle[f"leg.{side}"] = (.09 * sign * wave, -sign * .19, 0)
                    angle[f"leg_tip.{side}"] = (.08, sign * .12, 0)
            elif action_name == "hide":
                tuck = smooth(0, 1, t)
                offset["body"] = (0, -.10 * tuck, -.87 * tuck)
                scale["body"] = (1 - .30 * tuck, 1 - .79 * tuck, 1 - .21 * tuck)
                angle["body"] = (.24 * tuck, 0, 0)
                angle["head"] = (.27 * tuck, 0, 0)
                for side, sign in (("L", -1), ("R", 1)):
                    angle[f"arm.{side}"] = (0, sign * .53 * tuck, sign * .99 * tuck)
                    angle[f"leg.{side}"] = (-.52 * tuck, -sign * .31 * tuck, 0)
            else:  # Падение на спину, удар о землю и короткая отдача.
                fall = smooth(.09, .69, t)
                recoil = sin(pi * smooth(.65, 1, t))
                flinch = sin(pi * smooth(0, .31, t))
                angle["body"] = (1.55 * fall - .12 * recoil, .10 * flinch, .12 * fall)
                offset["body"] = (0, -.43 * fall, -.86 * fall + .12 * recoil + .045 * flinch)
                scale["body"] = (1 + .14 * fall, 1 + .07 * fall, 1 - .5 * fall)
                angle["head"] = (.23 * flinch - .16 * recoil, 0, 0)
                for side, sign in (("L", -1), ("R", 1)):
                    angle[f"arm.{side}"] = (.17 * recoil, -sign * .44 * flinch, sign * -.19 * fall)
                    angle[f"leg.{side}"] = (.15 * fall - .26 * recoil, -sign * .12 * fall, 0)

            for pose in rig.pose.bones:
                if pose.name == "brain_socket":
                    continue
                basis = rest[pose.name]
                inverse = inverse_rest[pose.name]
                rotation = Euler(angle.get(pose.name, (0, 0, 0)), "XYZ").to_matrix()
                pose.rotation_mode = "QUATERNION"
                pose.rotation_quaternion = (inverse @ rotation @ basis).to_quaternion()
                pose.location = inverse @ Vector(offset.get(pose.name, (0, 0, 0)))
                pose.scale = scale.get(pose.name, (1, 1, 1))
                for prop in ("rotation_quaternion", "location", "scale"):
                    pose.keyframe_insert(data_path=prop, frame=frame, group=pose.name)
    rig.animation_data.action = None
    for pose in rig.pose.bones:
        pose.matrix_basis.identity()
    scene.frame_set(0)


def build_rock():
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=.8)
    rock = bpy.context.object
    rock.name = "Boulder"
    stone = material("Slate • vertex tint", "757370", .93, vertex_color=True)
    rock.data.materials.append(stone)
    for vertex in rock.data.vertices:
        p = vertex.co
        broad, fine, _ = noise.noise_vector(1.95 * p + Vector((1.1, 2.0, 5.2)))
        p *= 1 + broad * .21 + fine * .075
        p.z *= .88
        if p.z < -.48:
            p.z = -.48 + (p.z + .48) * .54
    rock.data.update()

    colors = rock.data.color_attributes.new(name="Tint", type="FLOAT_COLOR", domain="CORNER")
    gray, moss_color = map(linear_color, ("757370", MOSS))
    for polygon in rock.data.polygons:
        p = polygon.center
        mottling = noise.noise_vector(p * 4.2 + Vector((3, 0, 1)))[0]
        moss = smooth(.16, .50, p.z + mottling * .48) * smooth(.08, .73, polygon.normal.z)
        shade = 1 + mottling * .41 + noise.noise_vector(p * 14)[1] * .18
        for index in polygon.loop_indices:
            colors.data[index].color = (*(gray * shade).lerp(moss_color * shade, moss * .94), 1)
    parts = [rock]
    rock_surface = surface(rock)
    shell_mat = material("Boulder limpet ivory", "E2CA9D", .78)
    opening = material("Boulder limpet opening", "755441", .83)
    for origin, radius in (((.47, 1, .32), .105), ((.58, 1, .16), .077), ((-.44, -1, .25), .095)):
        direction = Vector(origin).normalized()
        p, n, _, _ = rock_surface.ray_cast(direction * 2, -direction)
        parts.append(shell("Boulder limpet", p - n * .008, n, radius, shell_mat, opening))
    return join(parts, "Boulder")


def export_glb(path, objects, *, animated=False):
    activate(objects[0])
    for obj in objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", use_selection=True,
        export_yup=True, export_apply=True, export_skins=animated,
        export_vertex_color="NAME", export_vertex_color_name="Tint", export_all_vertex_colors=False,
        export_morph=animated, export_morph_animation=False,
        export_animations=animated, export_animation_mode="ACTIONS",
        export_anim_single_armature=True, export_anim_slide_to_zero=True,
    )


def render_preview(path, rig):
    scene = bpy.context.scene
    rig.animation_data.action = bpy.data.actions["idle"]
    scene.frame_set(11)
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = scene.render.resolution_y = 1024
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.use_stamp_date = False
    scene.render.use_stamp_render_time = False
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world = bpy.data.worlds.new("Slate studio")
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.20, .29, .33, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .24

    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -.006))
    bpy.context.object.data.materials.append(material("Studio floor", "233742", .89))

    def aim(obj, point):
        obj.rotation_euler = (Vector(point) - obj.location).to_track_quat("-Z", "Y").to_euler()

    def area(name, location, energy, color, size):
        lamp = bpy.data.lights.new(name, "AREA")
        lamp.energy, lamp.color, lamp.shape, lamp.size = energy, color, "DISK", size
        obj = bpy.data.objects.new(name, lamp)
        bpy.context.collection.objects.link(obj)
        obj.location = location
        aim(obj, (0, 0, .94))

    area("Warm key", (-3, 4, 5.2), 510, (1.0, .83, .67), 3.8)
    area("Cool fill", (3.4, 2.7, 2.9), 290, (.65, .85, 1.0), 3.1)
    area("Back light", (1.2, -3.4, 4.2), 650, (.52, .78, 1.0), 2.7)
    camera_data = bpy.data.cameras.new("Portrait")
    camera_data.lens = 66
    camera = bpy.data.objects.new("Portrait", camera_data)
    bpy.context.collection.objects.link(camera)
    camera.location = (-2.15, 4.48, 2.54)
    aim(camera, (0, 0, .99))
    scene.camera = camera
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="Путь к rock_star.glb")
    parser.add_argument("--rock", action="store_true", help="Обновить только rock.glb")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    out = args.out.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    clear_scene()
    if not args.rock:
        star, rig = build_star()
        animate(rig)
        export_glb(out, [rig, star], animated=True)
        star.data.shape_keys.key_blocks["Blink"].value = 0
        render_preview(out.with_name("preview.png"), rig)
        clear_scene()
    rock = build_rock()
    export_glb(out.with_name("rock.glb"), [rock])


if __name__ == "__main__":
    main()
