"""Процедурная Арья для Godot. Blender 5.0.1, метры, лицо вдоль +Y."""
import argparse
from math import cos, exp, pi, sin, sqrt, tau
from pathlib import Path
import sys

import bpy
from mathutils import Euler, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from rock_star import activate, clear_scene, ellipsoid, material, mesh_object, render_preview


UP = Vector((0, 0, 1))
FRONT = Vector((0, 1, 0))
SIDES = (("L", -1), ("R", 1))
FPS = 30
RELEASE_FRAME = 11  # Кадр отпускания кинжала: 11 / 30 ≈ 0.37 с.
CLOAK_COLUMNS = (-.27, -.09, .09, .27)
PALETTE = {
    "Skin": ("D6A385", .65), "Skin shade": ("B47B66", .69), "Lips": ("955F53", .68),
    "Sclera": ("E6D8C3", .46), "Eyes": ("35251C", .34), "Pupils": ("1A1615", .3),
    "Chestnut": ("33241A", .73), "Chestnut light": ("4C3523", .68),
    "Linen": ("757066", .93), "Linen seam": ("908577", .86),
    "Doublet": ("54402E", .77), "Leather seam": ("74583E", .78),
    "Trousers": ("38332F", .89), "Boot leather": ("423024", .75),
    "Sole": ("2C211B", .86), "Pouch leather": ("5E4531", .79),
    "Steel": ("D9E0F2", .29), "Dark steel": ("929BAA", .38),
    "Old brass": ("A38558", .46), "Cloak": ("807057", .93),
}


def smooth(a, b, x):
    t = min(1., max(0., (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def fixed(bone):
    return lambda _p: {bone: 1.}


def between(lower, upper, a, b):
    def weights(p):
        t = smooth(a, b, p.z)
        return {lower: 1 - t, upper: t}
    return weights


def oval_point(ring, theta):
    x, y, z, width, depth = ring
    return Vector((x + width * cos(theta), y + depth * sin(theta), z))


def loft(name, rings, mat, sides=24, *, fabric=None, bands=()):
    """Замкнутая оболочка из колец с однозначным порядком треугольников."""
    verts = []
    for i, ring in enumerate(rings):
        for k in range(sides):
            theta = tau * k / sides
            point = oval_point(ring, theta)
            verts.append(fabric(point, i, theta) if fabric else point)
    faces = [tuple(reversed(range(sides)))]
    for i in range(len(rings) - 1):
        for k in range(sides):
            a = i * sides + k
            b = i * sides + (k + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(range(len(verts) - sides, len(verts))))
    obj = mesh_object(name, verts, faces, mat)
    for begin, end, band in bands:
        obj.data.materials.append(band)
        for i in range(begin, end):
            for f in obj.data.polygons[1 + i * sides:1 + (i + 1) * sides]:
                f.material_index = len(obj.data.materials) - 1
    return obj


def cord(name, path, radii, mat, *, sides=7, aspect=1, ref=FRONT):
    points = list(map(Vector, path))
    verts = []
    for i, (p, radius) in enumerate(zip(points, radii)):
        tangent = (points[min(i + 1, len(points) - 1)] - points[max(0, i - 1)]).normalized()
        across = tangent.cross(ref).normalized()
        normal = across.cross(tangent)
        for k in range(sides):
            theta = k * tau / sides
            verts.append(p + radius * (cos(theta) * across + aspect * sin(theta) * normal))
    faces = [tuple(reversed(range(sides)))]
    for i in range(len(points) - 1):
        for j in range(sides):
            a = i * sides + j
            b = i * sides + (j + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(range(len(verts) - sides, len(verts))))
    return mesh_object(name, verts, faces, mat)


def panel(name, points, thickness, mat):
    """Тонкая пластина, задняя сторона смещена внутрь по Y."""
    verts = list(map(Vector, points))
    count = len(verts)
    verts += [p - FRONT * thickness for p in verts]
    faces = [tuple(range(count)), tuple(reversed(range(count, 2 * count)))]
    faces.extend((i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count))
    return mesh_object(name, verts, faces, mat, soft=False)


def interpolate(rings, count):
    for i in range(count + 1):
        t = i * (len(rings) - 1) / count
        index = min(int(t), len(rings) - 2)
        yield tuple(x + (y - x) * (t - index) for x, y in zip(rings[index], rings[index + 1]))


def select_all(objects):
    activate(objects[0])
    for obj in objects[1:]:
        obj.select_set(True)


def merge(objects, name):
    select_all(objects)
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    obj.data.name = name
    return obj


def build_rig():
    data = bpy.data.armatures.new("Traveller skeleton")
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

    bone("root", (0, 0, 0), (0, 0, .35), deform=False)
    bone("hips", (0, 0, .94), (0, 0, 1.105), "root")
    bone("spine", (0, 0, 1.105), (0, 0, 1.285), "hips")
    bone("chest", (0, 0, 1.285), (0, 0, 1.46), "spine")
    bone("neck", (0, 0, 1.46), (0, 0, 1.58), "chest")
    bone("head", (0, 0, 1.58), (0, 0, 1.88), "neck")
    bone("mask_socket", (0, 0, 2.10), (0, 0, 2.22), "head", deform=False)
    for side, sign in SIDES:
        shoulder = (.185 * sign, 0, 1.415)
        elbow = (.272 * sign, 0, 1.167)
        wrist = (.348 * sign, .013, .958)
        bone(f"shoulder.{side}", (.063 * sign, 0, 1.432), shoulder, "chest")
        bone(f"upper_arm.{side}", shoulder, elbow, f"shoulder.{side}")
        bone(f"forearm.{side}", elbow, wrist, f"upper_arm.{side}")
        bone(f"hand.{side}", wrist, (.363 * sign, .017, .864), f"forearm.{side}")
        hip = (.092 * sign, 0, .945)
        knee = (.105 * sign, .034, .541)
        ankle = (.115 * sign, -.004, .149)
        bone(f"thigh.{side}", hip, knee, "hips")
        bone(f"shin.{side}", knee, ankle, f"thigh.{side}")
        bone(f"foot.{side}", ankle, (.115 * sign, .154, .065), f"shin.{side}")
    bone("hood", (0, -.089, 1.438), (0, -.212, 1.36), "chest")
    for i, end_x in enumerate(CLOAK_COLUMNS, 1):
        start = (end_x * .70, -.104, 1.423)
        mid = (end_x * .89, -.237, 1.112)
        end = (end_x, -.312, .68)
        bone(f"cloak.{i}", start, mid, "chest")
        bone(f"cloak_tip.{i}", mid, end, f"cloak.{i}")
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


class Model:
    def __init__(self, rig):
        self.rig = rig
        self.materials = {name: material(name, color, rough) for name, (color, rough) in PALETTE.items()}
        for name in ("Steel", "Dark steel", "Old brass"):
            self.materials[name].node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = .46
        self.parts = []
        self.blink = {}

    def add(self, obj, weights, automatic=False):
        self.parts.append((obj, fixed(weights) if isinstance(weights, str) else weights, automatic))
        return obj

    def shape(self, name, rings, shade, weights, *, sides=24, automatic=False, fabric=None, bands=()):
        materials = [(a, b, self.materials[m]) for a, b, m in bands]
        return self.add(loft(name, rings, self.materials[shade], sides, fabric=fabric, bands=materials),
                        weights, automatic)

    def bean(self, name, center, sizes, shade, weights, *, normal=UP, ico=False):
        return self.add(ellipsoid(name, center, sizes, self.materials[shade], normal=normal, ico=ico), weights)

    def seam(self, name, path, radii, shade, weights, **options):
        return self.add(cord(name, path, radii, self.materials[shade], **options), weights)

    def plate(self, name, points, thickness, shade, weights):
        return self.add(panel(name, points, thickness, self.materials[shade]), weights)

    def skin(self, name):
        automatic = [part for part, _, use_heat in self.parts if use_heat]
        if automatic:
            select_all(automatic)
            self.rig.select_set(True)
            bpy.context.view_layer.objects.active = self.rig
            bpy.ops.object.parent_set(type="ARMATURE_AUTO")
        for obj, distribute, use_heat in self.parts:
            weights = [distribute(vertex.co) for vertex in obj.data.vertices]
            if use_heat:
                # На стыках сохраняем управляемый переход и ограничиваем набор соседними костями.
                for vertex, row in zip(obj.data.vertices, weights):
                    heat = {obj.vertex_groups[group.group].name: group.weight for group in vertex.groups}
                    if not heat:
                        continue
                    for bone in row.keys() & heat.keys():
                        if .04 < row[bone] < .96:
                            row[bone] = .86 * row[bone] + .14 * heat[bone]
            obj.vertex_groups.clear()
            for vertex, row in zip(obj.data.vertices, weights):
                total = sum(v for v in row.values() if v > .0001)
                for bone, value in row.items():
                    if value <= .0001:
                        continue
                    group = obj.vertex_groups.get(bone) or obj.vertex_groups.new(name=bone)
                    group.add([vertex.index], value / total, "REPLACE")
        obj = merge([part for part, _, _ in self.parts], name)
        obj.parent = self.rig
        mod = next((mod for mod in obj.modifiers if mod.type == "ARMATURE"), None)
        if mod is None:
            mod = obj.modifiers.new("Skin", "ARMATURE")
        mod.object = self.rig
        if self.blink:
            obj.shape_key_add(name="Basis")
            blink = obj.shape_key_add(name="Blink")
            blink.value = 0
            for vertex, key in zip(obj.data.vertices, blink.data):
                target = self.blink.get(tuple(round(c, 6) for c in vertex.co))
                if target is not None:
                    key.co = target
        return obj


def torso_weights(p):
    top = smooth(1.205, 1.344, p.z)
    bottom = 1 - smooth(1.015, 1.191, p.z)
    return {"hips": bottom, "spine": 1 - bottom - top, "chest": top}


def dress_torso(m):
    tunic = ((0, 0, .815, .168, .112), (0, 0, .84, .181, .112),
             (0, 0, .96, .164, .111), (0, 0, 1.06, .143, .105),
             (0, 0, 1.22, .152, .113), (0, 0, 1.385, .190, .107),
             (0, 0, 1.434, .184, .089), (0, 0, 1.484, .067, .059))

    def linen(point, row, theta):
        lower = 1 - smooth(.84, .955, point.z)
        point.z += lower * (.015 * cos(4 * theta) + .008 * sin(7 * theta))
        point.y *= 1 + .058 * lower * cos(12 * theta)
        return point

    m.shape("Linen tunic", list(interpolate(tunic, 12)), "Linen", torso_weights,
            sides=28, automatic=True, fabric=linen, bands=((0, 1, "Linen seam"),))
    doublet = ((0, 0, .976, .158, .116), (0, 0, 1.062, .150, .113),
               (0, 0, 1.208, .166, .128), (0, 0, 1.366, .205, .119),
               (0, -.003, 1.411, .210, .112), (0, 0, 1.462, .132, .073))

    def quilting(point, row, theta):
        u = 8 * theta - row * pi / 4
        v = 8 * theta + row * pi / 4
        a = abs(sin(u * .5)) * abs(sin(v * .5))
        point.x += cos(theta) * .010 * a
        point.y += sin(theta) * .012 * a
        return point

    m.shape("Quilted riding doublet", list(interpolate(doublet, 18)), "Doublet", torso_weights,
            sides=40, fabric=quilting, bands=((0, 1, "Leather seam"), (17, 18, "Leather seam")))
    m.shape("High folded collar", ((0, 0, 1.421, .093, .074), (0, 0, 1.452, .092, .072),
                                (0, .004, 1.503, .080, .069), (0, .004, 1.511, .079, .066)),
            "Doublet", "chest", bands=((2, 3, "Leather seam"),))
    for sign in (-1, 1):
        m.plate("Collar tab", ((sign*.011, .075, 1.489), (sign*.064, .068, 1.511),
                               (sign*.070, .084, 1.468), (sign*.028, .091, 1.429)),
                .012, "Leather seam", "chest")
    for i, z in enumerate((1.088, 1.131, 1.174, 1.217, 1.26)):
        m.seam("Doublet lacing", ((-.031, .122, z - .008), (0, .141, z + .004), (.03, .127, z + .011)),
               (.0045, .0045, .0038), "Leather seam", torso_weights, sides=5)

    # Перевязь из двух половин огибает грудь и спину.
    path = ((-.184, .056, 1.421), (-.132, .109, 1.383), (-.067, .134, 1.325),
            (.010, .143, 1.259), (.079, .122, 1.187), (.138, .081, 1.101))
    for sign in (-1, 1):
        m.seam("Cross-body bandolier", [(x, y * sign, z) for x, y, z in path],
               (.022,) * len(path), "Boot leather", torso_weights, aspect=.27)
    for i, (x, y, z) in enumerate(path[1:5]):
        m.seam("Bandolier dagger sleeve", ((x-.053, y+.005, z-.026), (x, y+.017, z-.008),
               (x+.025, y+.014, z+.003)), (.010, .017, .014), "Pouch leather", torso_weights, aspect=.61)
        m.seam("Bandolier handle", ((x+.019, y+.018, z), (x+.047, y+.019, z+.012),
                                   (x+.070, y+.014, z+.021)),
               (.009, .009, .007), "Sole", torso_weights, aspect=.89)
        m.bean("Bandolier rivet", (x+.047, y+.026, z+.013), (.011, .008, .011),
               "Old brass", torso_weights, ico=True)

    belt = ((0, 0, .952, .170, .124), (0, 0, .967, .177, .127),
            (0, 0, 1.014, .172, .122), (0, 0, 1.026, .168, .119))
    m.shape("Main belt", belt, "Boot leather", "hips", sides=36,
            bands=((0, 1, "Leather seam"), (2, 3, "Leather seam")))
    m.seam("Offset buckle", ((.027, .131, .972), (.074, .131, .971), (.087, .122, .984),
                             (.080, .122, 1.011), (.028, .132, 1.014),
                             (.018, .133, 1.), (.027, .131, .972)),
           (.006,) * 7, "Old brass", "hips", sides=6)
    m.bean("Folded belt pouch", (.163, .055, .924), (.058, .042, .072), "Pouch leather", "hips")
    m.plate("Pouch tab", ((.111, .088, .964), (.178, .096, .985), (.213, .077, .951),
                          (.175, .104, .922), (.129, .100, .934)), .015, "Leather seam", "hips")
    m.bean("Pouch stud", (.17, .110, .938), (.009, .005, .009), "Old brass", "hips", ico=True)

    # Узкие ножны на левом бедре отклонены назад от шага.
    m.seam("Sheathed blade", ((-.192, -.190, .432), (-.191, -.112, .63),
           (-.192, -.053, .82), (-.192, -.008, .965)),
           (.007, .017, .021, .023), "Boot leather", "hips", sides=8, aspect=.72)
    m.seam("Scabbard tip", ((-.192, -.199, .421), (-.192, -.190, .440), (-.192, -.182, .463)),
           (.005, .013, .015), "Dark steel", "hips", aspect=.78)
    m.seam("Tapered sword grip", ((-.192, -.011, .961), (-.196, .029, 1.038),
                                 (-.202, .058, 1.108)),
           (.014, .015, .011), "Sole", "hips", aspect=.8)
    m.seam("Asymmetric sword guard", ((-.256, -.002, 1.008), (-.225, -.002, .972),
           (-.192, -.002, .968), (-.162, -.002, .978), (-.138, -.002, .958)),
           (.004, .009, .010, .008, .004), "Dark steel", "hips", aspect=.78)
    m.bean("Sword pommel", (-.202, .060, 1.113), (.019, .016, .014), "Dark steel", "hips", ico=True)


def dress_limbs(m):
    for side, sign in SIDES:
        def make_rings(rows):
            return [(sign*x, y, z, width, depth) for x, y, z, width, depth in rows]

        def arm(p, side=side):
            sleeve = smooth(1.334, 1.444, p.z)
            bracer = 1 - smooth(1.085, 1.237, p.z)
            return {f"shoulder.{side}": sleeve, f"upper_arm.{side}": 1 - sleeve - bracer,
                    f"forearm.{side}": bracer}

        sleeve = make_rings(((.348, .012, .958, .034, .030), (.344, .011, .981, .040, .033),
            (.321, .007, 1.042, .038, .034), (.297, .001, 1.111, .048, .042),
            (.270, 0, 1.165, .047, .043), (.253, 0, 1.214, .053, .049),
            (.234, .003, 1.281, .057, .055), (.204, 0, 1.363, .073, .065),
            (.186, -.002, 1.415, .069, .057), (.177, -.004, 1.457, .024, .024)))
        m.shape("Shirt sleeve " + side, sleeve, "Linen", arm, sides=22, automatic=True,
                bands=((0, 3, "Boot leather"), (3, 4, "Linen seam"), (7, 9, "Doublet")))
        bracer = make_rings(((.347, .012, .968, .039, .035), (.339, .010, .986, .045, .038),
                             (.311, .004, 1.061, .044, .044), (.296, .001, 1.110, .053, .047),
                             (.293, .001, 1.122, .050, .045)))
        m.shape("Bracer " + side, bracer, "Boot leather", arm, sides=20,
                bands=((0, 1, "Leather seam"), (3, 4, "Leather seam")))
        for x, z in ((.322, 1.036), (.312, 1.065), (.302, 1.092)):
            m.bean("Bracer rivet", (sign*x, .043, z), (.009, .005, .009), "Old brass", arm, ico=True)
        grip = f"hand.{side}"
        m.shape("Gloved palm " + side, make_rings(((.365, .018, .862, .033, .029),
                (.365, .017, .885, .045, .033), (.361, .011, .918, .041, .031),
                (.351, .012, .952, .033, .026), (.348, .014, .969, .025, .024))),
                "Boot leather", grip, sides=20, bands=((0, 1, "Skin"),))
        for finger in range(4):
            x = sign * (.333 + finger * .020)
            m.bean("Knuckle", (x, .036, .879 + .003 * abs(finger - 1.5)),
                   (.012, .013, .021), "Skin", grip, ico=True)
        m.bean("Folded thumb", (sign*.332, .040, .921), (.016, .020, .025), "Skin", grip, ico=True)

        leg = between(f"shin.{side}", f"thigh.{side}", .482, .625)
        thigh = make_rings(((.113, -.003, .13, .046, .044), (.114, .003, .20, .053, .050),
            (.113, -.011, .30, .065, .061), (.109, .006, .40, .061, .057),
            (.105, .028, .50, .063, .056), (.104, .030, .55, .064, .063),
            (.098, .014, .67, .077, .071), (.093, .005, .79, .085, .081),
            (.089, 0, .91, .091, .086), (.087, 0, .972, .076, .071)))
        m.shape("Fitted trousers " + side, thigh, "Trousers", leg, sides=22, automatic=True)
        cuff = make_rings(((.114, -.002, .121, .049, .052), (.115, 0, .174, .055, .055),
            (.114, -.007, .249, .068, .064), (.112, -.006, .315, .073, .070),
            (.109, .001, .368, .071, .067), (.108, .010, .403, .068, .064),
            (.108, .009, .423, .067, .065)))
        m.shape("Boot shaft " + side, cuff, "Boot leather", f"shin.{side}", sides=22,
                bands=((4, 6, "Leather seam"),))
        for i in range(3):
            z = .233 + i * .041
            m.seam("Boot stitch", ((sign*.084, .054, z), (sign*.112, .065, z-.009),
                                  (sign*.139, .053, z+.005)), (.0043, .0046, .0038),
                   "Leather seam", f"shin.{side}", sides=5)
        foot = make_rings(((.116, .063, .003, .063, .130), (.116, .065, .018, .072, .141),
            (.115, .063, .043, .073, .145), (.115, .054, .067, .071, .135),
            (.114, .032, .088, .065, .104), (.114, .003, .121, .055, .065),
            (.114, -.002, .161, .046, .051), (.114, -.002, .174, .044, .049)))
        m.shape("Soft boot " + side, foot, "Boot leather", f"foot.{side}", sides=24,
                bands=((0, 2, "Sole"), (2, 3, "Leather seam")))


def sculpt_head(m):
    m.shape("Neck", ((0, 0, 1.447, .062, .057), (0, 0, 1.502, .057, .055),
                    (0, .003, 1.555, .059, .059), (0, .007, 1.597, .076, .063)),
            "Skin", between("neck", "head", 1.52, 1.583))
    skull = ((0, .036, 1.548, .022, .040), (0, .033, 1.569, .058, .068),
             (0, .021, 1.603, .091, .093), (0, .009, 1.645, .118, .106),
             (0, .002, 1.685, .134, .115), (0, -.004, 1.731, .142, .121),
             (0, -.007, 1.782, .138, .120), (0, -.012, 1.832, .108, .095),
             (0, -.014, 1.865, .064, .062), (0, -.016, 1.884, .016, .020))

    def face_relief(p, _row, theta):
        if p.y > 0:
            x, _, z = p
            p.y += .011 * exp(-((abs(x)-.098)/.036)**2 - ((z-1.656)/.038)**2)
            p.y -= .009 * exp(-((abs(x)-.062)/.034)**2 - ((z-1.716)/.028)**2)
        return p

    m.shape("Sculpted face", list(interpolate(skull, 15)), "Skin", "head",
            sides=32, fabric=face_relief)
    for sign in (-1, 1):
        m.bean("Ear", (sign*.129, -.005, 1.678), (.023, .033, .041), "Skin", "head")
        m.bean("Ear fold", (sign*.140, .017, 1.679), (.014, .011, .023), "Skin shade", "head", ico=True)
        x, y, z = sign*.058, .108, 1.707
        m.bean("Eye white", (x, y, z), (.043, .025, .018), "Sclera", "head")
        m.bean("Dark iris", (x - sign*.004, .131, z), (.015, .008, .016), "Eyes", "head")
        m.bean("Pupil", (x - sign*.004, .137, z), (.007, .0036, .0105), "Pupils", "head", ico=True)
        m.bean("Catchlight", (x - sign*.004 - .004, .140, z + .006), (.003, .0018, .003),
               "Sclera", "head", ico=True)
        m.seam("Upper lash line", ((sign*.019, .123, 1.707), (sign*.035, .128, 1.721),
                   (sign*.060, .126, 1.727), (sign*.083, .118, 1.724), (sign*.099, .109, 1.712)),
               (.002, .0033, .0036, .003, .0015), "Eyes", "head", sides=6)
        m.seam("Concentrated brow", ((sign*.017, .117, 1.737), (sign*.038, .121, 1.746),
                   (sign*.062, .117, 1.751), (sign*.085, .108, 1.749), (sign*.110, .094, 1.738)),
               (.004, .008, .008, .006, .002), "Chestnut", "head", sides=7, aspect=.61)

        # Полоса века закрывает глаз, сохраняя неподвижный верхний край.
        verts, closed, faces = [], [], []
        columns, rows = 11, 5
        for row in range(rows):
            t = row / (rows - 1)
            for column in range(columns):
                u = -.99 + 1.98 * column / (columns - 1)
                cap = sqrt(1 - u*u)
                for coords, bottom in ((verts, .76), (closed, -.98)):
                    v = cap * (1 - t + bottom * t) * .99
                    coords.append(Vector((x + .046 * u, y + .040 * sqrt(max(0, 1-u*u-v*v)),
                                          z + .022 * v)))
        for j in range(rows - 1):
            for i in range(columns - 1):
                k = j * columns + i
                faces.append((k, k+1, k+1+columns, k+columns))
        m.add(mesh_object("Blink eyelid", verts, faces, m.materials["Skin"], recalculate=False), "head")
        m.blink.update({tuple(round(c, 6) for c in p): q for p, q in zip(verts, closed)})

    m.shape("Nose bridge", ((0, .105, 1.643, .020, .025), (0, .123, 1.654, .023, .027),
                            (0, .132, 1.665, .021, .028), (0, .114, 1.692, .016, .024),
                            (0, .101, 1.73, .013, .013)),
            "Skin", "head", sides=16)
    m.seam("Quiet mouth", ((-.038, .104, 1.614), (-.020, .115, 1.619), (0, .120, 1.618),
                         (.020, .113, 1.619), (.038, .102, 1.616)),
           (.002, .004, .004, .004, .002), "Lips", "head", sides=6, aspect=.63)
    m.seam("Lower lip", ((-.023, .112, 1.611), (0, .122, 1.608), (.021, .111, 1.612)),
           (.002, .005, .002), "Skin shade", "head", sides=6, aspect=.63)

    # Контур волос меняется по окружности: высокий спереди и низкий на затылке.
    columns, rows = 34, 10
    verts = [(0, -.012, 1.912)]
    for j in range(1, rows + 1):
        for i in range(columns):
            phi = tau * i / columns
            limit = 2.26 - .95 * smooth(0, .91, sin(phi)) + .065 * sin(3 * phi)
            theta = limit * j / rows
            ripple = 1 + .029 * cos(13 * phi + 2.5 * theta)
            verts.append((.154 * sin(theta) * cos(phi) * ripple,
                          -.014 + .139 * sin(theta) * sin(phi) * ripple,
                          1.731 + .181 * cos(theta)))
    faces = [(0, 1 + j, 1 + (j + 1) % columns) for j in range(columns)]
    for row in range(rows - 1):
        for i in range(columns):
            a = 1 + row * columns + i
            b = 1 + row * columns + (i + 1) % columns
            faces.append((a, a + columns, b + columns, b))
    m.add(mesh_object("Swept crown", verts, faces, m.materials["Chestnut"], recalculate=False), "head")
    m.bean("Tied bun", (0, -.146, 1.759), (.089, .070, .085), "Chestnut", "head")
    m.seam("Bun tie", ((-.071, -.186, 1.754), (-.046, -.206, 1.786), (0, -.215, 1.804),
                      (.051, -.202, 1.788), (.070, -.181, 1.761)),
           (.006, .009, .008, .009, .005), "Leather seam", "head", aspect=.78)
    windblown = (
        ((-.092, .058, 1.873), (-.064, .111, 1.843), (-.038, .137, 1.816), (-.058, .137, 1.789)),
        ((-.037, .033, 1.901), (.020, .102, 1.868), (.069, .124, 1.819), (.099, .100, 1.771)),
        ((.023, .001, 1.903), (.097, .073, 1.861), (.134, .087, 1.798), (.133, .075, 1.729)),
        ((-.090, .057, 1.856), (-.132, .072, 1.811), (-.137, .076, 1.749), (-.111, .078, 1.696)),
        ((.126, .022, 1.805), (.145, .025, 1.754), (.139, .040, 1.699), (.114, .048, 1.660)),
        ((-.110, -.058, 1.847), (-.148, -.040, 1.779), (-.155, -.022, 1.704), (-.134, -.020, 1.666)),
    )
    for i, path in enumerate(windblown):
        m.seam("Loose chestnut lock", list(interpolate(path, 8)),
               (.014, .021, .026, .027, .025, .022, .017, .010, .0015),
               "Chestnut light" if i in (0, 3) else "Chestnut", "head", sides=8, aspect=.57)


def build_cloak(rig):
    cloak = Model(rig)
    mat = cloak.materials["Cloak"]
    columns, rows = 29, 19
    verts, faces = [], []
    for row in range(rows):
        t = row / (rows - 1)
        for column in range(columns):
            u = -1 + 2 * column / (columns - 1)
            x = u * (.205 - .026 * sin(pi * t) + .106 * t)
            y = -.103 - .238 * smooth(0, 1, t) - (1 - u*u) * .045
            y += sin(11 * u + .7 * t) * (.009 + .019 * t)
            hem = (sin(18*u) * .018 + cos(29*u) * .018 + sin(51*u) * .012)
            trim = (0.057 * abs(u) + .026 * smooth(.25, .48, u) * (1 - smooth(.48, .65, u)))
            z = 1.470 - .805 * t - .059*u*u * (1 - t) + t**5 * (hem + trim)
            verts.append((x, y, z))
    for j in range(rows - 1):
        for i in range(columns - 1):
            a = j * columns + i
            faces.append((a, a + 1, a + 1 + columns, a + columns))

    def cape_weights(p):
        t = min(3., max(0., (p.x + .27) / .18))
        left = min(2, int(t))
        split = t - left
        low = 1 - smooth(.98, 1.24, p.z)
        chest = smooth(1.364, 1.462, p.z) * .72
        weights = {"chest": chest}
        for column, factor in ((left + 1, 1 - split), (left + 2, split)):
            weights[f"cloak.{column}"] = factor * (1 - chest) * (1 - low)
            weights[f"cloak_tip.{column}"] = factor * (1 - chest) * low
        return weights

    cloak.add(mesh_object("Frayed cape", verts, faces, mat, recalculate=False), cape_weights)
    # Откинутый капюшон — полый валик со складкой на затылке.
    path = ((-.188, -.039, 1.411), (-.159, -.113, 1.451), (-.126, -.174, 1.471),
            (-.077, -.217, 1.446), (0, -.240, 1.402), (.077, -.217, 1.446),
            (.126, -.174, 1.471), (.159, -.113, 1.451), (.188, -.039, 1.411))
    cloak.add(cord("Folded hood", path, (.023, .034, .047, .052, .052, .052, .047, .034, .023),
                   mat, sides=14, aspect=.76, ref=UP), "hood")
    cloak.add(cord("Hood binding", [(x, y-.014, z+.024) for x, y, z in path],
                   (.007,) * len(path), mat, sides=8, ref=UP), "hood")
    for x in (-.166, .166):
        cloak.bean("Clasp fold", (x, .006, 1.403), (.038, .045, .031), "Cloak", "hood", ico=True)
    return cloak.skin("Cloak")


def build_dagger(rig, mats):
    # Отдельный узел дочерний к hand.R, поэтому его можно скрыть при броске.
    x, z = .363, .904
    blade_tip = Vector((x+.023, .338, z+.013))
    vertices = [(x-.026, .080, z-.004), (x+.026, .080, z-.004),
                (x-.018, .231, z+.005), (x+.020, .230, z+.007),
                blade_tip, (x, .081, z+.010), (x+.004, .230, z+.015),
                (x, .081, z-.014), (x+.004, .230, z-.005)]
    faces = ((0, 5, 6, 2), (5, 1, 3, 6), (2, 6, 4), (6, 3, 4),
             (0, 2, 8, 7), (7, 8, 3, 1), (2, 4, 8), (8, 4, 3), (0, 7, 1, 5))
    blade = mesh_object("Tapered blade", vertices, faces, mats["Steel"], soft=False)
    guard = cord("Bent guard", ((x-.059, .080, z+.004), (x-.035, .069, z), (x, .067, z),
                 (x+.033, .075, z), (x+.046, .110, z+.005)), (.006, .008, .008, .007, .003),
                 mats["Dark steel"], sides=8, ref=UP)
    grip = cord("Leather grip", ((x, -.054, z), (x, -.032, z), (x, .046, z), (x, .073, z)),
                (.015, .018, .017, .014), mats["Boot leather"], sides=12, ref=UP)
    pommel = ellipsoid("Dagger pommel", (x, -.056, z), (.020, .018, .016), mats["Dark steel"], ico=True)
    dagger = merge([blade, guard, grip, pommel], "HandDagger")
    dagger.parent = rig
    dagger.parent_type = "BONE"
    dagger.parent_bone = "hand.R"
    bpy.context.view_layer.update()
    world = dagger.matrix_world.copy()
    # Геометрия собрана в координатах покоя, до привязки к кости.
    dagger.matrix_parent_inverse = world.inverted()
    bpy.context.view_layer.update()
    return dagger


def animate(rig):
    rest = {p.name: p.bone.matrix_local.to_3x3() for p in rig.pose.bones}
    inverse_rest = {name: basis.inverted() for name, basis in rest.items()}
    for name, frames in (("idle", 90), ("run", 18), ("attack_throw", 30), ("cast", 18), ("death", 36)):
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data_create().action = action
        for frame in range(frames + 1):
            t = frame / frames
            wave, swing = sin(tau*t), cos(tau*t)
            angles, positions = {}, {}
            cape_lift, cape_wave = -.065, .035
            # Стойка с весом на левой ноге служит исходной позой для жестов.
            positions["hips"] = (-.023, -.008, -.018)
            angles["hips"] = (.02, -.062, -.055)
            angles["spine"] = (-.052, .047, .052)
            angles["chest"] = (-.040, .028, -.055)
            angles["thigh.L"] = (.11, -.035, 0)
            angles["thigh.R"] = (-.105, .027, 0)
            angles["shin.L"] = (-.17, 0, 0)
            angles["shin.R"] = (-.11, 0, 0)
            angles["upper_arm.L"] = (.12, -.18, -.07)
            angles["upper_arm.R"] = (.29, .22, .10)
            angles["forearm.L"] = (.43, .06, -.06)
            angles["forearm.R"] = (.92, .18, .18)
            angles["hand.R"] = (-.72, .11, -.06)
            if name == "idle":
                positions["hips"] = (-.024, -.008, -.018 + .005 * wave)
                angles["chest"] = (-.050 + .021 * wave, .028, -.055)
                scan = sin(tau * (t - .22)) * exp(-((t - .65) / .16)**2)
                angles["head"] = (.012 * wave, -.030 * swing, -.29 * scan)
                cape_wave *= 1 + .18 * wave
            elif name == "run":
                positions["hips"] = (.034 * swing, 0, -.034 + .080 * abs(wave))
                angles["hips"] = (-.05, -.13 * swing, -.16 * wave)
                angles["spine"] = (-.17, .082 * swing, .23 * wave)
                angles["chest"] = (-.11, .047 * swing, .10 * wave)
                angles["head"] = (.13, -.055 * swing, -.11 * wave)
                cape_lift, cape_wave = -.72 - .085 * swing, .105
                for side, sign in SIDES:
                    kick = sign * wave
                    angles[f"thigh.{side}"] = (.87 * kick + .09, sign * .035, 0)
                    angles[f"shin.{side}"] = (-.28 - 1.02 * max(0, -sign * swing), 0, 0)
                    angles[f"foot.{side}"] = (.23 + .20 * kick, 0, 0)
                    angles[f"upper_arm.{side}"] = (-.74 * kick - .15, sign * .16, 0)
                    angles[f"forearm.{side}"] = (1.07 + .24 * kick, sign * .11, 0)
                    angles[f"hand.{side}"] = (-.68, 0, .08 * sign)
            elif name == "attack_throw":
                wind = smooth(0, 7, frame) * (1 - smooth(7, RELEASE_FRAME, frame))
                strike = smooth(7, RELEASE_FRAME, frame) * (1 - smooth(14, frames, frame))
                follow = smooth(11, 16, frame) * (1 - smooth(17, 29, frame))
                angles["hips"] = (.025 - .08 * strike, -.05, -.055 + .21 * wind - .25 * strike)
                positions["hips"] = (-.02, -.065 * wind + .20 * strike, -.023 - .09 * follow)
                angles["spine"] = (-.03 + .11 * wind - .21 * strike, .05 + .10 * wind, .05 - .22 * wind + .33 * strike)
                angles["chest"] = (-.035 + .15 * wind - .12 * strike, .03, -.055 - .29 * wind + .25 * strike)
                angles["head"] = (.034 + .043 * strike, -.09 * wind, .37 * wind - .29 * strike)
                angles["upper_arm.L"] = (.13 + 1.26 * wind + .74 * strike, -.19 - .10 * wind, -.08)
                angles["forearm.L"] = (.43 - .33 * wind + .37 * strike, .06, -.06)
                angles["upper_arm.R"] = (.29 - 2.64 * wind + 1.29 * strike - .44 * follow,
                                         .22 + .44 * wind - .21 * strike, .10 - .11 * strike)
                angles["forearm.R"] = (.9 + .55 * wind - .82 * strike + .48 * follow,
                                       .18 - .14 * strike, .18 - .20 * strike)
                angles["hand.R"] = (-.72 + .81 * wind - .74 * strike, .11 + .16 * wind, -.06)
                angles["thigh.L"] = (.11 + .40 * strike, -.055, .004)
                angles["shin.L"] = (-.17 - .36 * strike, 0, 0)
                angles["thigh.R"] = (-.105 - .60 * strike, .057, 0)
                angles["shin.R"] = (-.11 - .35 * strike, 0, 0)
                cape_lift -= .43 * strike + .07 * wind
                cape_wave += .06 * follow
            elif name == "cast":
                reach = smooth(0, .42, t) * (1 - smooth(.50, 1, t))
                angles["chest"] = (-.04 - .09 * reach, .028, -.055 - .22 * reach)
                angles["head"] = (.055 * reach, -.071 * reach, .17 * reach)
                angles["upper_arm.L"] = (.12 + 1.16 * reach, -.18 - .52 * reach, -.07 + .23 * reach)
                angles["forearm.L"] = (.43 + .25 * reach, .06, -.06)
                angles["hand.L"] = (.40 * reach, -.29 * reach, .27 * reach)
                cape_wave += .04 * reach
            else:
                falter = sin(pi*smooth(.0, .38, t))
                collapse = smooth(.08, .74, t)
                settle = sin(pi * smooth(.65, 1, t))
                positions["hips"] = (.69 * collapse, -.14 * collapse, -.75 * collapse + .03 * settle)
                angles["hips"] = (.16 * collapse, -1.42 * collapse, -.21 * collapse)
                angles["spine"] = (-.12 - .25 * falter, -.23 * collapse, -.12 * collapse)
                angles["chest"] = (.10 * collapse, .13 * sin(pi * smooth(.2, 1, t)), -.05)
                angles["head"] = (.40 * falter, -.14 * collapse - .13 * settle, -.19 * collapse)
                for side, sign in SIDES:
                    angles[f"thigh.{side}"] = ((.32 + .26 * sign) * collapse, .10 * sign, 0)
                    angles[f"shin.{side}"] = (-(.44 + .24 * sign) * collapse, 0, 0)
                    angles[f"upper_arm.{side}"] = (.27 + .86 * collapse, sign * (.20 + .29 * falter), 0)
                    angles[f"forearm.{side}"] = (.54 + .37 * falter, 0, sign * .14)
                cape_lift, cape_wave = -.28 * collapse, .085 * falter

            for i in range(1, 5):
                lag = sin(tau * t - .69 * i)
                angles[f"cloak.{i}"] = (cape_lift + cape_wave * lag, .021 * (i - 2.5) * swing, .038 * lag)
                angles[f"cloak_tip.{i}"] = (.50 * cape_lift + cape_wave * sin(tau*t - .69*i - .70),
                                            .025 * lag, .030 * lag)
            angles["hood"] = (.09 * cape_lift, .008 * wave, 0)
            for pose in rig.pose.bones:
                if pose.name == "mask_socket":
                    continue
                basis, inverse = rest[pose.name], inverse_rest[pose.name]
                model_rotation = Euler(angles.get(pose.name, (0, 0, 0)), "XYZ").to_matrix()
                pose.rotation_mode = "QUATERNION"
                pose.rotation_quaternion = (inverse @ model_rotation @ basis).to_quaternion()
                pose.location = inverse @ Vector(positions.get(pose.name, (0, 0, 0)))
                pose.keyframe_insert(data_path="rotation_quaternion", frame=frame, group=pose.name)
                pose.keyframe_insert(data_path="location", frame=frame, group=pose.name)
    rig.animation_data.action = None
    for pose in rig.pose.bones:
        pose.matrix_basis.identity()
    bpy.context.scene.frame_set(0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="Путь к arya.glb")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    out = args.out.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    clear_scene()
    bpy.context.scene.render.fps = FPS
    rig = build_rig()
    hero = Model(rig)
    dress_torso(hero)
    dress_limbs(hero)
    sculpt_head(hero)
    body = hero.skin("AryaBody")
    cloak = build_cloak(rig)
    dagger = build_dagger(rig, hero.materials)
    animate(rig)
    select_all([rig, body, cloak, dagger])
    bpy.ops.export_scene.gltf(
        filepath=str(out), export_format="GLB", use_selection=True,
        export_yup=True, export_apply=True, export_skins=True, export_morph=True,
        export_morph_animation=False, export_vertex_color="NONE",
        export_animations=True, export_animation_mode="ACTIONS",
        export_anim_single_armature=True, export_anim_slide_to_zero=True,
    )
    body.data.shape_keys.key_blocks["Blink"].value = 0
    render_preview(out.with_name("preview.png"), rig)


if __name__ == "__main__":
    main()
