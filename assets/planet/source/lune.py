# Genere les textures "lune" de la planete : couleur + normal map.
#
# Utilisation (depuis le dossier du projet) :
#   blender -b --python assets/planet/source/lune.py              (4096 x 2048)
#   blender -b --python assets/planet/source/lune.py -- 1024      (apercu rapide)
#
# Principe :
#   - Un plan dont les UV couvrent [0,1]. Pour chaque point UV, le shader calcule
#     la direction 3D correspondante sur la sphere de Godot (SphereMesh : u fait
#     le tour, v va du pole nord (haut de l'image) au pole sud). Les textures
#     procedurales (bruit, Voronoi) sont evaluees sur cette direction 3D : il n'y a
#     donc ni couture ni etirement aux poles.
#   - Cratères : plusieurs couches de Voronoi a des echelles differentes. Chaque
#     cellule tire au hasard un rayon, et si elle contient un cratere ou non.
#     Profil : cuvette + bourrelet (rim) + ejecta clairs autour des jeunes crateres.
#   - Mers (maria) : grandes zones sombres et plates (bruit basse frequence).
#   - On "bake" la couleur, puis le relief ; la normal map est calculee depuis le
#     relief en Python, en tenant compte de la geometrie de la sphere.
#   - Le .blend (lune.blend) est sauvegarde a cote pour voir/modifier les noeuds.
#
# Les reglages sont dans PARAMETRES ci-dessous.
import bpy, os, sys, math
import numpy as np

# ---------------------------------------------------------------- PARAMETRES
SEED = 7
# (echelle Voronoi, densite 0..1, profondeur) : petite echelle = gros crateres
CRATER_LAYERS = [
    (2.0, 0.50, 0.25),
    (4.0, 0.60, 0.30),
    (8.0, 0.70, 0.35),
    (16.0, 0.80, 0.40),
    (32.0, 0.85, 0.40),
    (60.0, 0.90, 0.40),
]
NORMAL_STRENGTH = 1.5   # exagere le relief dans la normal map
# ----------------------------------------------------------------------------

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "textures"))
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
W = int(argv[0]) if argv else 4096
H = W // 2
HEIGHT_SCALE = 20.0  # le relief est stocke en 0.5 + h * HEIGHT_SCALE

# --- scene vide + plan
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_plane_add(size=2)
plane = bpy.context.active_object
plane.name = "Lune_bake"
mat = bpy.data.materials.new("Lune")
mat.use_nodes = True
plane.data.materials.append(mat)
nt = mat.node_tree
N, L = nt.nodes, nt.links
N.clear()


def sock(v):
    return v


def math_node(op, a, b=None, c=None):
    n = N.new("ShaderNodeMath")
    n.operation = op
    for i, v in enumerate((a, b, c)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            n.inputs[i].default_value = v
        else:
            L.new(v, n.inputs[i])
    return n.outputs[0]


def vmath(op, a, b=None, scale=None):
    n = N.new("ShaderNodeVectorMath")
    n.operation = op
    for i, v in enumerate((a, b)):
        if v is None:
            continue
        if isinstance(v, (tuple, list)):
            n.inputs[i].default_value = v
        else:
            L.new(v, n.inputs[i])
    if scale is not None:
        if isinstance(scale, (int, float)):
            n.inputs["Scale"].default_value = scale
        else:
            L.new(scale, n.inputs["Scale"])
    return n.outputs[0]


def noise(vec, scale, detail=4.0, rough=0.5):
    n = N.new("ShaderNodeTexNoise")
    n.noise_dimensions = "3D"
    L.new(vec, n.inputs["Vector"])
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    return n


def smooth(edge0, edge1, x):
    n = N.new("ShaderNodeMapRange")
    n.interpolation_type = "SMOOTHSTEP"
    L.new(x, n.inputs["Value"])
    n.inputs["From Min"].default_value = edge0
    n.inputs["From Max"].default_value = edge1
    return n.outputs["Result"]


# --- UV -> direction 3D sur la sphere (convention SphereMesh de Godot)
tc = N.new("ShaderNodeTexCoord")
sep = N.new("ShaderNodeSeparateXYZ")
L.new(tc.outputs["UV"], sep.inputs[0])
u, vb = sep.outputs[0], sep.outputs[1]   # vb = 0 en bas de l'image = pole sud
theta = math_node("MULTIPLY", math_node("SUBTRACT", 1.0, vb), math.pi)
phi = math_node("MULTIPLY", u, 2.0 * math.pi)
st = math_node("SINE", theta)
comb = N.new("ShaderNodeCombineXYZ")
L.new(math_node("MULTIPLY", math_node("SINE", phi), st), comb.inputs[0])
L.new(math_node("COSINE", theta), comb.inputs[1])
L.new(math_node("MULTIPLY", math_node("COSINE", phi), st), comb.inputs[2])
P = vmath("ADD", comb.outputs[0], (SEED * 3.17, SEED * 1.91, SEED * 2.53))

# Leger gauchissement pour que les crateres ne soient pas des cercles parfaits
warp = noise(P, 5.0, 3.0)
P_warp = vmath("ADD", P, vmath("SCALE", vmath("SUBTRACT", warp.outputs["Color"], (0.5, 0.5, 0.5)), scale=0.03))

# --- Mers (maria) : 0 = hauts plateaux, 1 = mer
mare_noise = noise(P, 1.3, 5.0, 0.55).outputs["Fac"]
mare = smooth(0.54, 0.6, mare_noise)

height = math_node("MULTIPLY", mare, -0.004)
bright = None
dark = None
for k, (scale, density, depth) in enumerate(CRATER_LAYERS):
    off = (k * 17.3 + SEED, k * 5.7, k * 11.1)
    vor = N.new("ShaderNodeTexVoronoi")
    vor.voronoi_dimensions = "3D"
    vor.feature = "F1"
    L.new(vmath("ADD", P_warp, off), vor.inputs["Vector"])
    vor.inputs["Scale"].default_value = scale
    vor.inputs["Randomness"].default_value = 0.75  # points moins serres : les crateres ne debordent pas de leur cellule
    rnd = N.new("ShaderNodeSeparateColor")
    L.new(vor.outputs["Color"], rnd.inputs[0])
    r_rand, present_rand, age = rnd.outputs[0], rnd.outputs[1], rnd.outputs[2]

    radius = math_node("MULTIPLY_ADD", r_rand, 0.18, 0.08)           # rayon dans la cellule
    x = math_node("DIVIDE", vor.outputs["Distance"], radius)          # 0 au centre, 1 au bord
    present = math_node("LESS_THAN", present_rand, density)
    if scale >= 8.0:  # moins de crateres dans les mers (plus jeunes, lisses)
        present = math_node("MULTIPLY", present, math_node("MULTIPLY_ADD", mare, -0.6, 1.0))

    xc = math_node("MINIMUM", x, 1.0)
    bowl = math_node("SUBTRACT", math_node("MULTIPLY", xc, xc), 1.0)  # -1 au centre, 0 au bord
    t = math_node("MULTIPLY", math_node("SUBTRACT", x, 1.0), 3.5)
    rim = math_node("MULTIPLY", math_node("EXPONENT", math_node("MULTIPLY", math_node("MULTIPLY", t, t), -1.0)), 0.35)
    profile = math_node("ADD", bowl, rim)
    amp = math_node("MULTIPLY", radius, depth / scale)                # profondeur ~ taille
    height = math_node("ADD", height, math_node("MULTIPLY", math_node("MULTIPLY", profile, amp), present))

    # Ejecta clairs autour des crateres jeunes (age proche de 1)
    fresh = smooth(0.6, 1.0, age)
    e = math_node("MULTIPLY", math_node("ABSOLUTE", math_node("SUBTRACT", x, 1.0)), -3.0)
    ej = math_node("MULTIPLY", math_node("MULTIPLY", math_node("EXPONENT", e), fresh), present)
    bright = ej if bright is None else math_node("MAXIMUM", bright, ej)
    floor_dark = math_node("MULTIPLY", math_node("LESS_THAN", x, 0.9), present)
    dark = floor_dark if dark is None else math_node("MAXIMUM", dark, floor_dark)

# Petites bosses du sol
fine = noise(P, 120.0, 4.0, 0.6).outputs["Fac"]
height = math_node("ADD", height, math_node("MULTIPLY", math_node("SUBTRACT", fine, 0.5), 0.0006))

# --- Couleur (gris lunaire)
n_big = noise(P, 4.0, 4.0).outputs["Fac"]
n_mid = noise(P, 25.0, 5.0).outputs["Fac"]
alb = math_node("ADD", 0.46, math_node("MULTIPLY", math_node("SUBTRACT", n_big, 0.5), 0.12))
alb = math_node("ADD", alb, math_node("MULTIPLY", math_node("SUBTRACT", n_mid, 0.5), 0.10))
# mers : plus sombres
alb = math_node("ADD", math_node("MULTIPLY", alb, math_node("MULTIPLY_ADD", mare, -0.5, 1.0)), 0.0)
alb = math_node("ADD", alb, math_node("MULTIPLY", bright, 0.22))
alb = math_node("SUBTRACT", alb, math_node("MULTIPLY", dark, 0.04))
alb = math_node("MAXIMUM", alb, 0.05)
tint = N.new("ShaderNodeCombineColor")
L.new(alb, tint.inputs[0])
L.new(math_node("MULTIPLY", alb, 0.97), tint.inputs[1])
L.new(math_node("MULTIPLY", alb, 0.93), tint.inputs[2])
albedo_out = tint.outputs[0]
height_out = math_node("MULTIPLY_ADD", height, HEIGHT_SCALE, 0.5)

emit = N.new("ShaderNodeEmission")
out = N.new("ShaderNodeOutputMaterial")
L.new(emit.outputs[0], out.inputs["Surface"])
img_node = N.new("ShaderNodeTexImage")
N.active = img_node

# --- Bake
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 1
scene.render.bake.margin = 0
plane.select_set(True)
bpy.context.view_layer.objects.active = plane


def bake(socket, name, is_float):
    img = bpy.data.images.new(name, W, H, float_buffer=is_float, alpha=False)
    if is_float:
        img.colorspace_settings.name = "Non-Color"
    img_node.image = img
    L.new(socket, emit.inputs["Color"])
    bpy.ops.object.bake(type="EMIT")
    return img


albedo = bake(albedo_out, "lune_albedo", False)
albedo.filepath_raw = os.path.join(OUT, "lune_albedo.png")
albedo.file_format = "PNG"
albedo.save()
print("albedo ok")

hmap = bake(height_out, "lune_height", True)
h = np.array(hmap.pixels[:], dtype=np.float32).reshape(H, W, 4)[:, :, 0]
h = (h - 0.5) / HEIGHT_SCALE  # relief en "rayons de planete"

# --- Normal map (espace tangent de SphereMesh : R = vers +u (est), G = vers le nord)
# Ligne 0 du tableau Blender = bas de l'image = pole sud.
rows = (np.arange(H) + 0.5) / H                    # vb
theta_r = (1.0 - rows) * math.pi
dx = np.maximum(np.sin(theta_r), 0.02)[:, None] * (2.0 * math.pi / W)
dy = math.pi / H
gx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) / (2.0 * dx)
hp = np.vstack([h[1:], h[-1:]])
hm = np.vstack([h[:1], h[:-1]])
gy = (hp - hm) / (2.0 * dy)                        # vers le haut de l'image = nord
nx, ny = -gx * NORMAL_STRENGTH, -gy * NORMAL_STRENGTH
inv = 1.0 / np.sqrt(nx * nx + ny * ny + 1.0)
nrm = np.ones((H, W, 4), dtype=np.float32)
nrm[:, :, 0] = nx * inv * 0.5 + 0.5
nrm[:, :, 1] = ny * inv * 0.5 + 0.5
nrm[:, :, 2] = inv * 0.5 + 0.5
nimg = bpy.data.images.new("lune_normal", W, H, alpha=False)
nimg.colorspace_settings.name = "Non-Color"
nimg.pixels.foreach_set(nrm.ravel())
nimg.filepath_raw = os.path.join(OUT, "lune_normal.png")
nimg.file_format = "PNG"
nimg.save()
print("normal ok, relief min/max (m sur rayon 80) :", float(h.min() * 80), float(h.max() * 80))

# Remet la sortie couleur et sauvegarde le .blend pour pouvoir regarder les noeuds
L.new(albedo_out, emit.inputs["Color"])
img_node.image = albedo
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "lune.blend"), compress=True)
