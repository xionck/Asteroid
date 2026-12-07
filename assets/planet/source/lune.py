# Genere la planete "lune" : maillage avec relief + textures couleur et normal map.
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
#   - Crateres jouables (vrais creux) : places un par un, sans superposition.
#   - Petits crateres (texture seulement) : couches de Voronoi. Chaque
#     cellule tire au hasard un rayon, et si elle contient un cratere ou non.
#     Profil : cuvette + bourrelet (rim) + ejecta clairs autour des jeunes crateres.
#   - Mers (maria) : grandes zones sombres et plates (bruit basse frequence).
#   - On "bake" la couleur, puis le relief en deux parties :
#       * relief "geometrie" (mers + grands crateres) -> deforme le maillage
#         assets/planet/lune.glb (vrais creux, avec collision dans Godot) ;
#       * relief "detail" (petits crateres + bosses) -> normal map, calculee en
#         Python en tenant compte de la geometrie de la sphere.
#   - Le maillage a les memes UV que la SphereMesh de Godot. Son import
#     (lune.glb.import) remplace le materiau par lune.tres et genere une
#     collision "trimesh" (generate/physics).
#   - Le .blend (lune.blend) est sauvegarde a cote pour voir/modifier les noeuds.
#
# Les reglages sont dans PARAMETRES ci-dessous.
import bpy, os, sys, math
import numpy as np

# ---------------------------------------------------------------- PARAMETRES
SEED = 7
# (echelle Voronoi, densite 0..1, profondeur, geometrie) : petite echelle = gros crateres.
# Rayon d'un cratere ~ (0.08..0.26) / echelle * 80 m. Ex. echelle 1 -> 6 a 21 m.
# geometrie = True : le cratere est un VRAI creux dans le maillage (le robot peut y
#   descendre). Profondeur = rapport profondeur/rayon : garder <= 0.25 sinon les
#   parois depassent ~45 deg et le robot glisse.
# geometrie = False : relief seulement dans la normal map (petits crateres).
CRATER_LAYERS = [
    # Vide : plus aucun faux cratere. Exemple de couche : (16.0, 0.20, 0.40, False)
]
# Crateres JOUABLES (vrais creux dans le maillage) : (nombre, rayon min, rayon max en m,
# profondeur / rayon). Places un par un, du plus grand au plus petit, sans qu aucun
# ne touche un autre (bourrelet compris). Garder profondeur / rayon <= 0.25.
GEO_CRATERS = [
    (8, 12.0, 30.0, 0.15),   # grands
    (12, 6.0, 12.0, 0.16),   # moyens
    (25, 3.0, 6.0, 0.15),    # petits
]
GEO_SPACING = 1.5   # distance mini entre centres = (r1 + r2) x ca (1.5 : les bourrelets ne se touchent pas)
GEO_POLE_MARGIN = 10.0  # aucun cratere jouable a moins de ca (m) des poles (maillage degenere)
MESH_SEGMENTS = 640     # segments autour de la sphere (anneaux = moitie) ; ~0.8 m a l'equateur
NORMAL_STRENGTH = 2.5   # exagere le relief dans la normal map
DEPTH_MULT = 1.7        # multiplie la profondeur des crateres de la normal map
RIM_HEIGHT = 0.55       # hauteur du bourrelet (relative a la profondeur)
FLOOR_DARKEN = 0.12     # assombrit le fond des crateres (albedo)
RIM_BRIGHTEN = 0.10     # eclaircit le bourrelet (albedo)
EJECTA_BRIGHT = 0.28    # luminosite des ejecta des crateres jeunes
GEO_MARK = 1.8         # les crateres JOUABLES (geometrie) sont plus marques dans la texture
GEO_FRESH = 0.5         # part des crateres jouables "jeunes" (avec ejecta clairs)
SCORCH_DARKEN = 0.7     # noircissement des projections d'impact (0 = aucun, 1 = noir)
SCORCH_REACH = 2.3      # portee des trainees noires (x rayon du cratere)
DUST_AMOUNT = 0.35      # opacite des depots de poussiere (0 = aucun)
DUST_BRIGHT = 0.62      # luminosite de la poussiere
DUST_SCALE = 9.0        # taille des plaques de poussiere (plus grand = plus petites)
DUST_GRAIN = 0.06       # force du grain fin du regolithe dans la couleur
DUST_GRAIN_SCALE = 300.0  # finesse du grain
SCORCH_RAYS = 4.0      # finesse des trainees (plus grand = trainees plus nombreuses et fines)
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

height_geo = math_node("MULTIPLY", mare, -0.004)  # relief du maillage
ZERO = math_node("MULTIPLY", mare, 0.0)
height_det = ZERO                                  # relief de la normal map
bright = ZERO
dark = ZERO
rim_light = ZERO
scorch = ZERO                                      # projections noircies (crateres jouables)
for k, (scale, density, depth, geo) in enumerate(CRATER_LAYERS):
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
    rim = math_node("MULTIPLY", math_node("EXPONENT", math_node("MULTIPLY", math_node("MULTIPLY", t, t), -1.0)), RIM_HEIGHT)
    profile = math_node("ADD", bowl, rim)
    amp = math_node("MULTIPLY", radius, (depth if geo else depth * DEPTH_MULT) / scale)  # profondeur ~ taille
    crater = math_node("MULTIPLY", math_node("MULTIPLY", profile, amp), present)
    if geo:
        height_geo = math_node("ADD", height_geo, crater)
    else:
        height_det = math_node("ADD", height_det, crater)

    # Ejecta clairs autour des crateres jeunes (age proche de 1)
    fresh = smooth(0.6, 1.0, age)
    e = math_node("MULTIPLY", math_node("ABSOLUTE", math_node("SUBTRACT", x, 1.0)), -3.0)
    ej = math_node("MULTIPLY", math_node("MULTIPLY", math_node("EXPONENT", e), fresh), present)
    # Fond plus sombre vers le centre (-bowl : 1 au centre, 0 au bord)
    floor_dark = math_node("MULTIPLY", math_node("MULTIPLY", bowl, -1.0), present)
    mark = GEO_MARK if geo else 1.0
    floor_dark = math_node("MULTIPLY", floor_dark, mark)
    dark = math_node("MAXIMUM", dark, floor_dark)
    # Bourrelet plus clair
    rim_b = math_node("MULTIPLY", math_node("DIVIDE", rim, RIM_HEIGHT), present)
    rim_b = math_node("MULTIPLY", rim_b, mark)
    ej = math_node("MULTIPLY", ej, mark)
    bright = math_node("MAXIMUM", bright, ej)
    rim_light = math_node("MAXIMUM", rim_light, rim_b)

# --- Crateres JOUABLES (vrais creux du maillage) : places un par un a la surface,
#     du plus grand au plus petit. Chaque nouveau cratere doit etre assez loin de
#     TOUS les autres (bourrelets compris) : aucun ne se superpose.
rng = np.random.default_rng(SEED)
craters = []  # (direction, rayon m, profondeur/rayon)
for count, r_min, r_max, depth in GEO_CRATERS:
    placed = 0
    for _ in range(20000):
        if placed == count:
            break
        c = rng.normal(size=3)
        c /= np.linalg.norm(c)
        r_m = rng.uniform(r_min, r_max)
        if abs(c[1]) > math.cos((GEO_POLE_MARGIN + r_m * GEO_SPACING) / 80.0):
            continue  # trop pres d'un pole
        # distance (arc, m) entre centres >= (r1 + r2) x GEO_SPACING
        if all(math.acos(min(1.0, float(c @ c2))) * 80.0 >= (r_m + r2) * GEO_SPACING
               for c2, r2, _ in craters):
            craters.append((c, r_m, depth))
            placed += 1
    print("crateres jouables %.0f-%.0f m : %d / %d places" % (r_min, r_max, placed, count))
gap = min((math.acos(min(1.0, float(a[0] @ b[0]))) * 80.0 / (a[1] + b[1])
           for i, a in enumerate(craters) for b in craters[i + 1:]), default=0.0)
print("ecart mini entre crateres jouables : %.2f x (somme des rayons)" % gap)
# Liste des crateres jouables pour les autres scripts (ex. placement du decor) :
# direction (repere Godot, depuis le centre de la planete), rayon en m (planete de 80 m).
import json
with open(os.path.join(HERE, "..", "lune_craters.json"), "w") as f:
    json.dump({"planet_radius": 80.0,
               "craters": [{"dir": [round(float(v), 6) for v in c], "radius": round(r_m, 3),
                            "depth_ratio": d} for c, r_m, d in craters]}, f, indent=1)
dir_w = vmath("SUBTRACT", P_warp, (SEED * 3.17, SEED * 1.91, SEED * 2.53))
for c, r_m, depth in craters:
    r_c = r_m / 80.0  # rayon en "rayons de planete" (corde ~ arc)
    dist = vmath("DISTANCE", dir_w, tuple(float(v) for v in c)).node.outputs["Value"]
    x = math_node("DIVIDE", dist, r_c)
    xc = math_node("MINIMUM", x, 1.0)
    bowl = math_node("SUBTRACT", math_node("MULTIPLY", xc, xc), 1.0)
    t = math_node("MULTIPLY", math_node("SUBTRACT", x, 1.0), 3.5)
    rim = math_node("MULTIPLY", math_node("EXPONENT", math_node("MULTIPLY", math_node("MULTIPLY", t, t), -1.0)), RIM_HEIGHT)
    height_geo = math_node("ADD", height_geo, math_node("MULTIPLY", math_node("ADD", bowl, rim), r_c * depth))
    dark = math_node("MAXIMUM", dark, math_node("MULTIPLY", bowl, -0.8 * GEO_MARK))
    rim_light = math_node("MAXIMUM", rim_light, math_node("MULTIPLY", rim, GEO_MARK / RIM_HEIGHT))
    if rng.random() < GEO_FRESH:  # ejecta clairs autour des crateres jeunes
        e = math_node("MULTIPLY", math_node("ABSOLUTE", math_node("SUBTRACT", x, 1.0)), -2.0)
        bright = math_node("MAXIMUM", bright, math_node("MULTIPLY", math_node("EXPONENT", e), GEO_MARK * 0.8))

    # Projection noircie : part du centre et s'etale en trainees (rayons) autour.
    # Direction "autour du cratere" = point projete sur le plan tangent au centre ;
    # un bruit lu sur cette direction normalisee ne depend que de l'angle -> rayons.
    cv = tuple(float(v) for v in c)
    along = vmath("DOT_PRODUCT", dir_w, cv).node.outputs["Value"]
    tang = vmath("NORMALIZE", vmath("SUBTRACT", dir_w, vmath("SCALE", cv, scale=along)))
    off = tuple(float(v) for v in rng.uniform(-50.0, 50.0, size=3))
    ray_n = noise(vmath("ADD", tang, off), SCORCH_RAYS, 2.0, 0.5).outputs["Fac"]
    ray = smooth(0.36, 0.62, ray_n)                  # 0 entre les trainees, 1 dessus
    # Longueur propre a chaque trainee : un 2e bruit angulaire, plus fin et sans
    # rapport avec le 1er -> certaines trainees courtes, d'autres longues.
    off2 = tuple(float(v) for v in rng.uniform(-50.0, 50.0, size=3))
    len_n = noise(vmath("ADD", tang, off2), SCORCH_RAYS * 2.5, 1.0, 0.5).outputs["Fac"]
    len_r = smooth(0.3, 0.75, len_n)                 # 0 = trainee courte, 1 = longue
    reach = math_node("MULTIPLY_ADD", math_node("MULTIPLY", ray, len_r),
                      SCORCH_REACH - 1.25, 1.25)       # base sombre jusqu au-dela du bord
    fall = math_node("SUBTRACT", 1.0, smooth(0.0, 1.0, math_node("DIVIDE", x, reach)))
    fall = math_node("POWER", fall, 0.9)            # dense du centre jusqu au bord
    scorch = math_node("MAXIMUM", scorch, fall)
# Projections en taches irregulieres (pas des rayons parfaitement nets)
scorch = math_node("MULTIPLY", scorch, math_node("MULTIPLY_ADD", smooth(0.3, 0.65, noise(P, 35.0, 4.0, 0.6).outputs["Fac"]), 0.5, 0.5))

# --- Poussiere : depots doux par plaques (bruit gauchi = formes de nappes, pas de
#     taches rondes) + accumulation au fond des crateres. 0 = sol nu, 1 = couvert.
dust_patch = smooth(0.45, 0.72, noise(P_warp, DUST_SCALE, 5.0, 0.6).outputs["Fac"])
dust_floor = math_node("MULTIPLY", smooth(0.3, 1.3, dark),
                       smooth(0.35, 0.65, noise(P, DUST_SCALE * 4.0, 3.0).outputs["Fac"]))
dust = math_node("MINIMUM", math_node("ADD", dust_patch, dust_floor), 1.0)

# Petites bosses du sol (la poussiere les adoucit) + grain fin du regolithe
fine = noise(P, 120.0, 4.0, 0.6).outputs["Fac"]
fine_amp = math_node("MULTIPLY_ADD", dust, -0.6 * 0.0006, 0.0006)
height_det = math_node("ADD", height_det, math_node("MULTIPLY", math_node("SUBTRACT", fine, 0.5), fine_amp))
grain = noise(P, DUST_GRAIN_SCALE, 2.0, 0.7).outputs["Fac"]
height_det = math_node("ADD", height_det, math_node("MULTIPLY", math_node("SUBTRACT", grain, 0.5), 0.00015))

# --- Couleur (gris lunaire)
n_big = noise(P, 4.0, 4.0).outputs["Fac"]
n_mid = noise(P, 25.0, 5.0).outputs["Fac"]
alb = math_node("ADD", 0.46, math_node("MULTIPLY", math_node("SUBTRACT", n_big, 0.5), 0.12))
alb = math_node("ADD", alb, math_node("MULTIPLY", math_node("SUBTRACT", n_mid, 0.5), 0.10))
# mers : plus sombres
alb = math_node("ADD", math_node("MULTIPLY", alb, math_node("MULTIPLY_ADD", mare, -0.5, 1.0)), 0.0)
alb = math_node("ADD", alb, math_node("MULTIPLY", bright, EJECTA_BRIGHT))
alb = math_node("ADD", alb, math_node("MULTIPLY", rim_light, RIM_BRIGHTEN))
alb = math_node("SUBTRACT", alb, math_node("MULTIPLY", dark, FLOOR_DARKEN))
alb = math_node("MULTIPLY", alb, math_node("MULTIPLY_ADD", scorch, -SCORCH_DARKEN, 1.0))
# poussiere : voile clair qui adoucit le contraste (n'efface pas les crateres)
alb = math_node("ADD", math_node("MULTIPLY", alb, math_node("MULTIPLY_ADD", dust, -DUST_AMOUNT, 1.0)),
                math_node("MULTIPLY", dust, DUST_AMOUNT * DUST_BRIGHT))
# grain fin du regolithe, partout
alb = math_node("ADD", alb, math_node("MULTIPLY", math_node("SUBTRACT", grain, 0.5), DUST_GRAIN))
alb = math_node("MAXIMUM", alb, 0.05)
tint = N.new("ShaderNodeCombineColor")
L.new(alb, tint.inputs[0])
L.new(math_node("MULTIPLY", alb, 0.97), tint.inputs[1])
L.new(math_node("MULTIPLY", alb, 0.93), tint.inputs[2])
albedo_out = tint.outputs[0]
height_geo_out = math_node("MULTIPLY_ADD", height_geo, HEIGHT_SCALE, 0.5)
height_det_out = math_node("MULTIPLY_ADD", height_det, HEIGHT_SCALE, 0.5)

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

def bake_height(socket, name):
    img = bake(socket, name, True)
    a = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)[:, :, 0]
    return (a - 0.5) / HEIGHT_SCALE  # relief en "rayons de planete"


h_geo = bake_height(height_geo_out, "lune_height_geo")
h = bake_height(height_det_out, "lune_height_detail")

# --- Normal map (espace tangent de SphereMesh : R = vers +u (est), G = vers le nord)
# Ligne 0 du tableau Blender = bas de l'image = pole sud.
rows = (np.arange(H) + 0.5) / H                    # vb
theta_r = (1.0 - rows) * math.pi
dx = np.maximum(np.sin(theta_r), 0.02)[:, None] * (2.0 * math.pi / W)
dy = math.pi / H
def gradient(a):
    """Pente (d hauteur / d distance) vers l'est et vers le nord."""
    ax = (np.roll(a, -1, axis=1) - np.roll(a, 1, axis=1)) / (2.0 * dx)
    ap = np.vstack([a[1:], a[-1:]])
    am = np.vstack([a[:1], a[:-1]])
    return ax, (ap - am) / (2.0 * dy)              # vers le haut de l'image = nord


gx, gy = gradient(h)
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
print("normal ok, relief detail min/max (m sur rayon 80) :", float(h.min() * 80), float(h.max() * 80))
print("relief maillage min/max (m sur rayon 80) :", float(h_geo.min() * 80), float(h_geo.max() * 80))
# Controle des pentes du maillage (hors poles, ou dx est force) : au-dela de 45 deg
# le robot glisse (floor_max_angle de Godot).
sx, sy = gradient(h_geo)
slope = np.degrees(np.arctan(np.hypot(sx, sy)))[H // 12: -H // 12]
print("pente maillage : max %.1f deg, %.3f %% de la surface > 45 deg"
      % (float(slope.max()), float((slope > 45.0).mean() * 100.0)))
# Meme controle a la resolution du maillage (la collision ne voit pas les details
# plus fins qu un triangle) : on echantillonne h_geo tous les `s` pixels.
s = max(1, W // MESH_SEGMENTS)
hs = h_geo[::s, ::s]
dxs = dx[::s] * s
mx = (np.roll(hs, -1, axis=1) - np.roll(hs, 1, axis=1)) / (2.0 * dxs)
my = (np.vstack([hs[1:], hs[-1:]]) - np.vstack([hs[:1], hs[:-1]])) / (2.0 * dy * s)
slope_m = np.degrees(np.arctan(np.hypot(mx, my)))[hs.shape[0] // 12: -hs.shape[0] // 12]
print("pente a la resolution du maillage : max %.1f deg, %.3f %% > 45 deg"
      % (float(slope_m.max()), float((slope_m > 45.0).mean() * 100.0)))

# --- Maillage : meme UV et meme orientation que la SphereMesh de Godot (rayon 20,
#     le noeud Planet est a l'echelle x4), deforme par le relief "geometrie".
SEG = MESH_SEGMENTS
RINGS = SEG // 2
RADIUS = 20.0


def sample(img, u, vb):
    """Lecture bilineaire de img (ligne 0 = bas) en (u, vb), u boucle."""
    x = u * W - 0.5
    y = np.clip(vb * H - 0.5, 0.0, H - 1.0)
    x0 = np.floor(x).astype(int)
    y0 = np.minimum(np.floor(y).astype(int), H - 2)
    fx, fy = x - x0, y - y0
    x0 %= W
    x1 = (x0 + 1) % W
    a = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    b = img[y0 + 1, x0] * (1 - fx) + img[y0 + 1, x1] * fx
    return a * (1 - fy) + b * fy


def godot_to_blender(d):
    # Godot (X, Y haut, Z) -> Blender (X, -Z, Y haut) ; l'export glTF refait l'inverse.
    return np.stack([d[..., 0], -d[..., 2], d[..., 1]], axis=-1)


# Sommets : pole nord, anneaux 1..RINGS-1 (SEG sommets chacun, sans doublon de couture), pole sud
jj, ii = np.meshgrid(np.arange(1, RINGS), np.arange(SEG), indexing="ij")
u_g = ii / SEG
v_g = jj / RINGS
th, ph = v_g * math.pi, u_g * 2.0 * math.pi
dirs = np.stack([np.sin(ph) * np.sin(th), np.cos(th), np.cos(ph) * np.sin(th)], axis=-1)
r = RADIUS * (1.0 + sample(h_geo, u_g, 1.0 - v_g))
ring_verts = (dirs * r[..., None]).reshape(-1, 3)
r_n = RADIUS * (1.0 + h_geo[-1].mean())
r_s = RADIUS * (1.0 + h_geo[0].mean())
verts = np.vstack([[0.0, r_n, 0.0], ring_verts, [0.0, -r_s, 0.0]])
verts = godot_to_blender(verts)
NP, SP = 0, len(verts) - 1


def vid(j, i):  # j = 1..RINGS-1
    return 1 + (j - 1) * SEG + (i % SEG)


faces, uvs = [], []  # uvs : (u, v_godot) par coin de face
for i in range(SEG):
    faces.append((NP, vid(1, i + 1), vid(1, i)))
    uvs.append(((i + 0.5) / SEG, 0.0, (i + 1) / SEG, 1 / RINGS, i / SEG, 1 / RINGS))
    for j in range(1, RINGS - 1):
        faces.append((vid(j, i), vid(j, i + 1), vid(j + 1, i + 1), vid(j + 1, i)))
        uvs.append((i / SEG, j / RINGS, (i + 1) / SEG, j / RINGS,
                    (i + 1) / SEG, (j + 1) / RINGS, i / SEG, (j + 1) / RINGS))
    j = RINGS - 1
    faces.append((vid(j, i), vid(j, i + 1), SP))
    uvs.append((i / SEG, j / RINGS, (i + 1) / SEG, j / RINGS, (i + 0.5) / SEG, 1.0))

me = bpy.data.meshes.new("Lune")
me.from_pydata(verts.tolist(), [], faces)
uv_layer = me.uv_layers.new(name="UVMap")
flat = np.array([c for f in uvs for c in f], dtype=np.float32).reshape(-1, 2)
flat[:, 1] = 1.0 - flat[:, 1]  # UV Blender : v vers le haut
uv_layer.data.foreach_set("uv", flat.ravel())
me.shade_smooth()
# Les faces doivent regarder vers l'exterieur
me.validate()
import bmesh
bm = bmesh.new()
bm.from_mesh(me)
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bm.to_mesh(me)
bm.free()
me.materials.append(bpy.data.materials.new("Planete"))  # remplace par lune.tres a l'import Godot

lune_obj = bpy.data.objects.new("Lune", me)
bpy.context.scene.collection.objects.link(lune_obj)
for o in bpy.context.scene.objects:
    o.select_set(o == lune_obj)
bpy.context.view_layer.objects.active = lune_obj
bpy.ops.export_scene.gltf(
    filepath=os.path.join(HERE, "..", "lune.glb"), export_format="GLB",
    use_selection=True, export_tangents=True, export_materials="EXPORT",
    export_yup=True)
print("maillage ok :", len(verts), "sommets,", len(faces), "faces")
plane.hide_set(True)

# Materiau texture dans le .blend (pour voir la planete dans Blender). Fait APRES
# l'export : le glb garde un materiau vide (Godot le remplace par lune.tres).
def tex(name, noncolor):
    p = os.path.join(OUT, name)
    img = bpy.data.images.load(p, check_existing=False)
    img.filepath = bpy.path.relpath(p, start=HERE)
    if noncolor:
        img.colorspace_settings.name = "Non-Color"
    return img

pm = me.materials[0]
pm.use_nodes = True
pn, pl = pm.node_tree.nodes, pm.node_tree.links
bsdf = pn["Principled BSDF"]
uvn = pn.new("ShaderNodeUVMap"); uvn.uv_map = "UVMap"; uvn.location = (-900, 0)
t_alb = pn.new("ShaderNodeTexImage"); t_alb.name = t_alb.label = "Albedo"; t_alb.location = (-600, 250)
t_alb.image = tex("lune_albedo.png", False)
t_nor = pn.new("ShaderNodeTexImage"); t_nor.name = t_nor.label = "Normal"; t_nor.location = (-600, -150)
t_nor.image = tex("lune_normal.png", True)
nmap = pn.new("ShaderNodeNormalMap"); nmap.space = "TANGENT"; nmap.uv_map = "UVMap"; nmap.location = (-300, -150)
for t_ in (t_alb, t_nor):
    pl.new(uvn.outputs["UV"], t_.inputs["Vector"])
pl.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])
pl.new(t_nor.outputs["Color"], nmap.inputs["Color"])
pl.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
bsdf.inputs["Roughness"].default_value = 1.0
bsdf.inputs["Specular IOR Level"].default_value = 0.2

# Remet la sortie couleur et sauvegarde le .blend pour pouvoir regarder les noeuds
L.new(albedo_out, emit.inputs["Color"])
img_node.image = albedo
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "lune.blend"), compress=True)
