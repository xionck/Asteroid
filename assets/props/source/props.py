# Placeholders de DECOR (rochers) et de STRUCTURES (base lunaire), + placement
# de quelques exemplaires sur la lune, hors des crateres jouables.
#
# Utilisation (depuis ce dossier, assets/props/source) :
#   blender -b --python props.py
#
# Produit :
#   - assets/props/<nom>.glb : un fichier par placeholder (origine = au sol, +Y en
#     haut dans Godot). Les pieces ont le suffixe "-convcol" : a l'import, Godot
#     leur ajoute une collision convexe (StaticBody3D).
#   - assets/props/source/props.blend :
#       scene "Bibliotheque" : les placeholders alignes, pour les regarder/modifier ;
#       scene "Lune" : la lune (maillage lie depuis lune.blend) + les exemplaires places.
#   - scenes/decor.tscn : les memes exemplaires, a instancier dans main.tscn.
#
# Le placement lit assets/planet/lune_craters.json (ecrit par lune.py) : aucun
# rocher, aucune structure ne tombe dans un cratere jouable (bourrelet compris).
import bpy, bmesh, os, math, json, random
from mathutils import Vector, Matrix, noise
from mathutils.bvhtree import BVHTree

# ---------------------------------------------------------------- PARAMETRES
SEED = 11
ROCKS_NEAR = 30          # rochers autour du point d'apparition du joueur
ROCKS_FAR = 50           # rochers repartis sur toute la lune
NEAR_RANGE = (8.0, 120.0)  # distance (m, sur la surface) des rochers "proches" au joueur
CRATER_MARGIN = 1.35     # aucun decor a moins de rayon x ca du centre d'un cratere
ROCK_MAX_SLOPE = 25.0    # pente max (deg) sous un rocher
STRUCT_MAX_SLOPE = 10.0  # pente max (deg) sous une structure
OUTPOST_DIST = 38.0      # distance (m) de l'avant-poste au point d'apparition, vers l'avant
PAD_DIST = 70.0          # distance (m) de la plateforme d'atterrissage
# ----------------------------------------------------------------------------

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))  # dossier du projet Godot
PROPS_DIR = os.path.normpath(os.path.join(HERE, ".."))
LUNE_BLEND = os.path.normpath(os.path.join(ROOT, "assets", "planet", "source", "lune.blend"))
CRATERS = os.path.join(ROOT, "assets", "planet", "lune_craters.json")
PLANET_SCALE = 4.0       # le noeud Planet de main.tscn est a l'echelle x4 (rayon 80 m)
SPAWN_DIR = Vector((0.0, 1.0, 0.0))   # joueur : +Y (Godot), regarde vers -Z
ENEMY_DIR = Vector((1.0, 0.0, 0.0))

rnd = random.Random(SEED)
bpy.ops.wm.read_factory_settings(use_empty=True)
lib_scene = bpy.context.scene
lib_scene.name = "Bibliotheque"


# ============================================================ MATERIAUX
def material(name, rgb, rough=0.9, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    m.diffuse_color = (*rgb, 1.0)
    return m


M_ROCK = material("PH_Rocher", (0.42, 0.40, 0.37))
M_ROCK_DARK = material("PH_Rocher_sombre", (0.28, 0.27, 0.26))
M_HULL = material("PH_Coque", (0.80, 0.80, 0.78), 0.5, 0.2)
M_ACCENT = material("PH_Accent", (0.95, 0.45, 0.08), 0.6)
M_DARK = material("PH_Metal_sombre", (0.18, 0.19, 0.21), 0.4, 0.6)
M_GLASS = material("PH_Vitre", (0.15, 0.35, 0.55), 0.15)
M_PANEL = material("PH_Panneau", (0.08, 0.12, 0.30), 0.25, 0.3)


# ============================================================ PRIMITIVES
def to_object(bm, name, mat, parent, coll):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = bpy.data.objects.new(name + "-convcol", me)  # suffixe : collision convexe dans Godot
    coll.objects.link(o)
    o.parent = parent
    return o


def box(name, size, loc, mat, parent, coll, rot_z=0.0, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect="EDGES")
    m = Matrix.Translation(loc) @ Matrix.Rotation(rot_z, 4, "Z")
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    return to_object(bm, name, mat, parent, coll)


def cylinder(name, r, h, loc, mat, parent, coll, seg=16, r_top=None, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r,
                          radius2=r if r_top is None else r_top, depth=h)
    m = Matrix.Translation(loc) @ (rot or Matrix.Identity(4)) @ Matrix.Translation((0, 0, h / 2))
    bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
    return to_object(bm, name, mat, parent, coll)


def dome(name, r, loc, mat, parent, coll):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=r)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -1e-4], context="VERTS")
    bmesh.ops.holes_fill(bm, edges=bm.edges[:], sides=0)
    bmesh.ops.translate(bm, vec=Vector(loc), verts=bm.verts)
    return to_object(bm, name, mat, parent, coll)


def rock(name, r, squash, loc, mat, parent, coll, seed, sink=0.3, rough=0.35):
    """Caillou : icosphere deformee par du bruit, aplatie, enfoncee dans le sol."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    off = Vector((seed * 7.1, seed * 3.3, seed * 5.7))
    for v in bm.verts:
        n = noise.noise(v.co * 1.3 + off) * rough + noise.noise(v.co * 3.1 + off) * rough * 0.35
        v.co *= 1.0 + n
        v.co = Vector((v.co.x * squash[0], v.co.y * squash[1], v.co.z * squash[2])) * r
    zcut = min(v.co.z for v in bm.verts) * 0.55
    for v in bm.verts:  # dessous aplati
        v.co.z = max(v.co.z, zcut)
    h = max(v.co.z for v in bm.verts) - zcut
    # origine = sol ; une part "sink" de la moitie basse est enterree
    bmesh.ops.translate(bm, vec=Vector(loc) + Vector((0, 0, -zcut - h * sink * 0.5)), verts=bm.verts)
    return to_object(bm, name, mat, parent, coll)


# ============================================================ PLACEHOLDERS
# Chaque placeholder : une collection (meme nom) dont la racine est un Empty a
# l'origine. "radius" = encombrement au sol (m), utilise pour l'espacement.
PROPS = {}


def prop(name, kind, radius):
    def deco(build):
        coll = bpy.data.collections.new(name)
        root = bpy.data.objects.new(name, None)
        root.empty_display_type = "PLAIN_AXES"
        coll.objects.link(root)
        build(root, coll)
        PROPS[name] = {"kind": kind, "radius": radius, "coll": coll, "root": root}
        return build
    return deco


# --- Decor : rochers
@prop("rocher_petit", "decor", 0.8)
def _(p, c):
    rock("rocher", 0.7, (1.0, 0.85, 0.65), (0, 0, 0), M_ROCK, p, c, 1)


@prop("rocher_moyen", "decor", 1.6)
def _(p, c):
    rock("rocher", 1.5, (1.0, 0.8, 0.7), (0, 0, 0), M_ROCK, p, c, 2)


@prop("rocher_gros", "decor", 3.6)
def _(p, c):
    rock("rocher", 3.2, (1.15, 0.9, 0.75), (0, 0, 0), M_ROCK_DARK, p, c, 3, rough=0.3)


@prop("dalle", "decor", 2.2)
def _(p, c):
    rock("dalle", 2.0, (1.0, 0.7, 0.28), (0, 0, 0), M_ROCK, p, c, 4, sink=0.4, rough=0.25)


@prop("aiguille", "decor", 1.2)
def _(p, c):
    rock("aiguille", 1.0, (0.8, 0.7, 2.6), (0, 0, 0), M_ROCK_DARK, p, c, 5, sink=0.2, rough=0.3)


@prop("amas_rochers", "decor", 2.4)
def _(p, c):
    rock("rocher_a", 0.9, (1.0, 0.9, 0.7), (0, 0, 0), M_ROCK, p, c, 6)
    rock("rocher_b", 0.6, (1.0, 0.8, 0.7), (1.2, 0.5, 0), M_ROCK, p, c, 7)
    rock("rocher_c", 0.45, (1.0, 0.9, 0.6), (-0.9, 0.9, 0), M_ROCK_DARK, p, c, 8)
    rock("rocher_d", 0.35, (1.0, 1.0, 0.7), (0.3, -1.1, 0), M_ROCK, p, c, 9)


# --- Structures : base lunaire
@prop("module_habitat", "structure", 4.5)
def _(p, c):
    box("coque", (7.0, 4.0, 3.0), (0, 0, 1.7), M_HULL, p, c, bevel=0.3)
    box("socle", (7.4, 4.4, 0.4), (0, 0, 0.2), M_DARK, p, c)
    box("sas", (1.6, 2.0, 2.4), (4.2, 0, 1.4), M_HULL, p, c, bevel=0.15)
    box("porte", (0.1, 1.2, 1.9), (5.0, 0, 1.3), M_ACCENT, p, c)
    box("bande", (7.05, 4.05, 0.3), (0, 0, 2.6), M_ACCENT, p, c)
    box("hublot", (2.5, 0.1, 0.6), (-1.0, -2.02, 2.0), M_GLASS, p, c)


@prop("dome", "structure", 4.8)
def _(p, c):
    cylinder("anneau", 4.6, 0.8, (0, 0, 0), M_DARK, p, c, seg=24)
    dome("dome", 4.3, (0, 0, 0.8), M_GLASS, p, c)
    box("entree", (2.0, 2.0, 2.2), (4.6, 0, 1.1), M_HULL, p, c, bevel=0.1)


@prop("tour_antenne", "structure", 1.6)
def _(p, c):
    box("base", (2.2, 2.2, 0.8), (0, 0, 0.4), M_DARK, p, c)
    cylinder("mat", 0.25, 9.0, (0, 0, 0.8), M_HULL, p, c, seg=8)
    cylinder("parabole", 1.6, 0.8, (0, 0, 0), M_HULL, p, c, seg=16, r_top=0.2,
             rot=Matrix.Translation((0, 0, 8.0)) @ Matrix.Rotation(math.radians(-120), 4, "X"))
    box("feu", (0.4, 0.4, 0.4), (0, 0, 10.0), M_ACCENT, p, c)


@prop("conteneur", "structure", 2.2)
def _(p, c):
    box("caisse", (4.0, 2.0, 2.0), (0, 0, 1.0), M_ACCENT, p, c, bevel=0.08)
    box("cadre", (4.1, 2.1, 0.25), (0, 0, 0.12), M_DARK, p, c)


@prop("panneau_solaire", "structure", 2.4)
def _(p, c):
    cylinder("pied", 0.15, 1.8, (0, 0, 0), M_DARK, p, c, seg=8)
    pan = box("panneau", (4.0, 2.0, 0.1), (0, 0, 0), M_PANEL, p, c)
    pan.data.transform(Matrix.Translation((0, 0, 2.0)) @ Matrix.Rotation(math.radians(30), 4, "X"))


@prop("plateforme", "structure", 6.5)
def _(p, c):
    cylinder("dalle", 6.2, 0.4, (0, 0, 0), M_DARK, p, c, seg=24)
    cylinder("cercle", 3.0, 0.42, (0, 0, 0), M_ACCENT, p, c, seg=24)
    cylinder("centre", 2.6, 0.44, (0, 0, 0), M_DARK, p, c, seg=24)
    for k in range(4):
        a = k * math.pi / 2
        box("feu_%d" % k, (0.4, 0.4, 0.5), (5.6 * math.cos(a), 5.6 * math.sin(a), 0.4), M_ACCENT, p, c)


# Bibliotheque : placeholders alignes dans la scene "Bibliotheque",
# deux rangees : decor devant, structures derriere
for name, d in PROPS.items():
    inst = bpy.data.objects.new("bib_" + name, None)
    inst.instance_type = "COLLECTION"
    inst.instance_collection = d["coll"]
    lib_scene.collection.objects.link(inst)
xs = {"decor": 0.0, "structure": 0.0}
for name, d in PROPS.items():
    o = bpy.data.objects["bib_" + name]
    k = d["kind"]
    o.location = (xs[k] + d["radius"], 0 if k == "decor" else 14, 0)
    xs[k] += 2 * d["radius"] + 3


# ============================================================ EXPORT .glb
def export_prop(name):
    d = PROPS[name]
    tmp = bpy.data.scenes.new("tmp_export")
    tmp.collection.children.link(d["coll"])
    win = bpy.context.window
    win.scene = tmp
    for o in tmp.objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(PROPS_DIR, name + ".glb"), export_format="GLB",
        use_selection=True, export_materials="EXPORT", export_yup=True,
        export_apply=True)
    win.scene = lib_scene
    tmp.collection.children.unlink(d["coll"])
    bpy.data.scenes.remove(tmp)


for name in PROPS:
    export_prop(name)
print("export ok :", ", ".join(PROPS))


# ============================================================ PLACEMENT
def g2b(v):  # Godot (X, Y haut, Z) -> Blender (X, -Z, Y haut)
    return Vector((v.x, -v.z, v.y))


def b2g(v):
    return Vector((v.x, v.z, -v.y))


# Lune : on lie le maillage de lune.blend (mis a jour si on regenere la lune)
with bpy.data.libraries.load(LUNE_BLEND, link=True, relative=True) as (src, dst):
    dst.meshes = ["Lune"]
lune_mesh = dst.meshes[0]
moon_scene = bpy.data.scenes.new("Lune")
moon = bpy.data.objects.new("Lune", lune_mesh)
moon.scale = (PLANET_SCALE,) * 3
moon_scene.collection.objects.link(moon)

verts = [v.co * PLANET_SCALE for v in lune_mesh.vertices]
polys = [tuple(p.vertices) for p in lune_mesh.polygons]
bvh = BVHTree.FromPolygons(verts, polys)

craters = json.load(open(CRATERS))["craters"]
craters = [(Vector(c["dir"]).normalized(), c["radius"]) for c in craters]
R = 80.0


def arc(a, b):  # distance (m) le long de la surface entre deux directions
    return math.acos(max(-1.0, min(1.0, a.dot(b)))) * R


def ray(d):
    db = g2b(d)
    hit, _, _, _ = bvh.ray_cast(db * 200.0, -db)
    return None if hit is None else b2g(hit)


def surface(d, r_item):
    """Point de surface (Godot) dans la direction d, pente (deg) et normale du sol
    moyennee sur l'empreinte (r_item) : 4 points autour, comme un pied a 4 appuis."""
    c = ray(d)
    if c is None:
        return None
    e, nth = tangent_frame(d)
    k = max(r_item * 0.7, 0.5)
    p = [ray(offset_dir(d, e, nth, de, dn)) for de, dn in ((k, 0), (-k, 0), (0, k), (0, -k))]
    if any(q is None for q in p):
        return None
    n = (p[0] - p[1]).cross(p[2] - p[3]).normalized()
    if n.dot(d) < 0:
        n = -n
    # le point le plus bas de l'empreinte : la structure ne flotte pas
    low = min([c] + p, key=lambda q: q.dot(d))
    pos = d * low.dot(d)
    return pos, math.degrees(d.angle(n)), n


def in_crater(d, r_item):
    return any(arc(d, c) < rc * CRATER_MARGIN + r_item for c, rc in craters)


def tangent_frame(up):
    t = up.cross(Vector((0, 0, 1)))
    if t.length < 0.1:
        t = up.cross(Vector((1, 0, 0)))
    t.normalize()
    return t, up.cross(t).normalized()


def offset_dir(base, east, north, de, dn):
    return (base + (east * de + north * dn) / R).normalized()


placed = []  # (nom du prop, direction, position Godot, basis Godot 3x3, rayon)


def free_spot(d, r_item, ignore=()):
    if abs(d.y) > 0.97:  # poles (maillage degenere)
        return False
    if in_crater(d, r_item):
        return False
    if arc(d, SPAWN_DIR) < 6.0 + r_item or arc(d, ENEMY_DIR) < 4.0 + r_item:
        return False
    # ignore : exemplaires d'un meme groupe (avant-poste), deja espaces a la main
    return all(arc(d, q[1]) > r_item + q[4] + 1.0 for i, q in enumerate(placed) if i not in ignore)


def place(name, d, yaw, tilt_to_normal, max_slope, sink=0.0, ignore=()):
    r_item = PROPS[name]["radius"]
    if not free_spot(d, r_item, ignore):
        return False
    s = surface(d, r_item)
    if s is None or s[1] > max_slope:
        return False
    pos, _, n = s
    up = n if tilt_to_normal else d
    e, nth = tangent_frame(up)
    fwd = (nth * math.cos(yaw) + e * math.sin(yaw)).normalized()
    x_ax = up.cross(fwd).normalized()  # basis Godot : X, Y = haut, Z = arriere (-fwd)
    z_ax = x_ax.cross(up).normalized()
    basis = Matrix((x_ax, up, z_ax)).transposed()  # colonnes X, Y, Z
    pos = pos - d * sink
    placed.append((name, d, pos, basis, r_item))
    return True


# --- Avant-poste : devant le joueur (il regarde vers -Z), sur un terrain plat
OUTPOST = [  # (prop, est, nord, yaw en degres) dans le repere local de l'avant-poste
    ("module_habitat", 0.0, 0.0, 0),
    ("dome", 11.0, 1.0, 0),
    ("tour_antenne", -7.5, 5.0, 0),
    ("conteneur", 2.0, -7.0, 90),
    ("conteneur", 6.5, -7.5, 75),
    ("panneau_solaire", -6.5, -5.0, 0),
    ("panneau_solaire", -11.5, -5.0, 0),
    ("panneau_solaire", -9.0, -10.0, 0),
]


def try_outpost(center):
    up = center
    e, nth = tangent_frame(up)
    snapshot = len(placed)
    for name, de, dn, yaw in OUTPOST:
        if not place(name, offset_dir(center, e, nth, de, dn), math.radians(yaw), False, STRUCT_MAX_SLOPE, 0.15,
                     ignore=range(snapshot, len(placed))):
            del placed[snapshot:]
            return False
    return True


def search_near(target, radius_m, fn, tries=4000):
    e, nth = tangent_frame(target)
    for k in range(tries):
        rr = radius_m * math.sqrt(k / tries)
        a = rnd.uniform(0, 2 * math.pi)
        if fn(offset_dir(target, e, nth, rr * math.cos(a), rr * math.sin(a))):
            return True
    return False


ahead = Vector((0, math.cos(OUTPOST_DIST / R), -math.sin(OUTPOST_DIST / R)))
print("avant-poste :", search_near(ahead, 40.0, try_outpost))
side = Vector((-math.sin(PAD_DIST / R), math.cos(PAD_DIST / R), 0))
print("plateforme :", search_near(side, 40.0,
      lambda d: place("plateforme", d, rnd.uniform(0, 6.28), False, STRUCT_MAX_SLOPE, 0.1)))

# --- Rochers
ROCK_MIX = [("rocher_petit", 5), ("rocher_moyen", 4), ("rocher_gros", 1.5),
            ("dalle", 1.5), ("aiguille", 1), ("amas_rochers", 2)]


def random_rock():
    tot = sum(w for _, w in ROCK_MIX)
    x_ = rnd.uniform(0, tot)
    for n_, w in ROCK_MIX:
        x_ -= w
        if x_ <= 0:
            return n_
    return ROCK_MIX[0][0]


def place_rock(d):
    name = random_rock()
    sink = PROPS[name]["radius"] * 0.08
    return place(name, d, rnd.uniform(0, 2 * math.pi), True, ROCK_MAX_SLOPE, sink)


def random_dir():
    v = Vector((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, 1)))
    return v.normalized()


n_near = n_far = 0
for _ in range(20000):
    if n_near == ROCKS_NEAR:
        break
    d = random_dir()
    if NEAR_RANGE[0] < arc(d, SPAWN_DIR) < NEAR_RANGE[1] and place_rock(d):
        n_near += 1
for _ in range(20000):
    if n_far == ROCKS_FAR:
        break
    if place_rock(random_dir()):
        n_far += 1
print("rochers : %d proches, %d ailleurs" % (n_near, n_far))
worst = min((arc(q[1], c) / rc for q in placed for c, rc in craters))
print("distance mini decor / centre de cratere : %.2f x rayon du cratere" % worst)

# --- Scene "Lune" de props.blend : un Empty "instance de collection" par exemplaire
dec_coll = bpy.data.collections.new("Decor")
st_coll = bpy.data.collections.new("Structures")
moon_scene.collection.children.link(dec_coll)
moon_scene.collection.children.link(st_coll)
counts = {}
names = []
for name, d, pos, basis, _ in placed:
    counts[name] = counts.get(name, 0) + 1
    node = "%s_%02d" % (name, counts[name])
    names.append(node)
    o = bpy.data.objects.new(node, None)
    o.instance_type = "COLLECTION"
    o.instance_collection = PROPS[name]["coll"]
    # repere Godot -> Blender : C * M * C^-1
    C = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
    mb = (C @ basis @ C.inverted()).to_4x4()
    mb.translation = g2b(pos)
    o.matrix_world = mb
    (dec_coll if PROPS[name]["kind"] == "decor" else st_coll).objects.link(o)

# Soleil + vue pour regarder dans Blender
sun_data = bpy.data.lights.new("Soleil", "SUN")
sun_data.energy = 4.0
sun = bpy.data.objects.new("Soleil", sun_data)
sun.rotation_euler = (math.radians(50), 0, math.radians(30))
moon_scene.collection.objects.link(sun)
bpy.context.window.scene = moon_scene

# ============================================================ decor.tscn (Godot)
ext = {n: i + 1 for i, n in enumerate(n_ for n_ in PROPS if any(q[0] == n_ for q in placed))}
lines = ["[gd_scene format=3]", ""]
for n_, i in ext.items():
    lines.append('[ext_resource type="PackedScene" path="res://assets/props/%s.glb" id="%d_%s"]' % (n_, i, n_))
lines += ["",
          '[node name="Decor" type="Node3D"]', "",
          '[node name="Rochers" type="Node3D" parent="."]', "",
          '[node name="Structures" type="Node3D" parent="."]', ""]
for node, (name, d, pos, b, _) in zip(names, placed):
    parent = "Rochers" if PROPS[name]["kind"] == "decor" else "Structures"
    rows = [b[r][c] for r in range(3) for c in range(3)]
    vals = ", ".join("%.6g" % v for v in rows + list(pos))
    lines.append('[node name="%s" parent="%s" instance=ExtResource("%d_%s")]' % (node, parent, ext[name], name))
    lines.append("transform = Transform3D(%s)" % vals)
    lines.append("")
with open(os.path.join(ROOT, "scenes", "decor.tscn"), "w", newline="\n") as f:
    f.write("\n".join(lines))
print("decor.tscn :", len(placed), "exemplaires")

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "props.blend"), compress=True, relative_remap=True)
