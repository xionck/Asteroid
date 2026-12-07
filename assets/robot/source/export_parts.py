# Exporte chaque piece de Robot_modulaire.blend en glTF dans assets/robot/parts/.
#
# Utilisation (depuis le dossier du projet) :
#   blender -b assets/robot/source/Robot_modulaire.blend --python assets/robot/source/export_parts.py
#   blender -b ... --python ... -- chassis corps     (seulement certaines pieces)
#
# Regles du .blend :
#   - un objet = une piece, nom = nom du fichier exporte (chassis, corps, propulseur,
#     antenne, bras_gauche, bras_droit). "roue_avant_droite" est exportee en "roue"
#     et sert pour les 6 roues dans Godot.
#   - l'ORIGINE de l'objet = son point d'attache (le socket dans robot.tscn).
#   - la position de l'objet dans le .blend ne compte pas : seule la forme
#     autour de l'origine est exportee. Si tu deplaces une piece, deplace aussi
#     son socket dans scenes/robot/robot.tscn.
#   - materiaux : garder les noms Robot_Corps / Robot_Bas (Godot les remplace par
#     assets/robot/materials/*.tres). Les images ne sont pas exportees.
import bpy, os, sys
from mathutils import Matrix

HERE = os.path.dirname(bpy.data.filepath)
OUT = os.path.normpath(os.path.join(HERE, "..", "parts"))
ONLY = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT_NAMES = {"roue_avant_droite": "roue"}
SKIP = {"roue_avant_gauche", "roue_milieu_gauche", "roue_arriere_gauche",
        "roue_milieu_droite", "roue_arriere_droite"}

for src in [o for o in bpy.data.collections["Robot"].objects if o.type == "MESH"]:
    if src.name in SKIP:
        continue
    name = EXPORT_NAMES.get(src.name, src.name)
    if ONLY and name not in ONLY:
        continue
    # on place la piece a l'origine du monde le temps de l'export (le .blend
    # n'est pas enregistre, donc rien n'est modifie)
    old_name = src.name
    src.parent = None
    src.matrix_world = Matrix.Identity(4)
    src.name = name
    bpy.ops.object.select_all(action="DESELECT")
    src.select_set(True)
    bpy.context.view_layer.objects.active = src
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUT, name + ".gltf"), export_format="GLTF_SEPARATE",
        use_selection=True, export_apply=True, export_yup=True,
        export_animations=False, export_skins=False, export_image_format="NONE")
    src.name = old_name
    print("exporte :", name)
