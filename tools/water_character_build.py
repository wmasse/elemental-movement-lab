# Builds the WATER hero ("Sael, the Tide-Walker") and exports assets/characters/water/water.glb
#
#   blender.exe --background --python tools/water_character_build.py -- [preview_dir] [--noexport] [--variant=a|b|c] [--out=path]
#
# Second-generation build (the first one is kept as water_v1.glb; its script is in git history).
# Everything shared with the other heroes lives in tools/hero_lib.py.
#
# The design: a ferry-pilgrim who follows the tide. Shape language: waves, drops and long
# falling curves; nothing has a corner. A deep hood whose peak curls over like a breaking wave,
# a calm pearl mask with closed eyes and one coral bead, a mantle with a hem of wave crests,
# very wide sleeves with long falling tails, a robe open at the front over a tabard, the obi
# tied in a great bow whose sashes trail behind, hood streamers, a pilgrim's lantern at the hip.
# Value plan: navy under-layers and linings (rest), cobalt robe (middle), sea-foam hems and
# sashes, the pearl mask (light), coral only on the beads.
#
# Pass 3 (seen from behind at game distance, where the player sees him): he was a dark, narrow
# column with a spike on top. Now the outline is a breaking wave over a broad mantle over a calm
# bell of a robe, and the values fall from the top down: pale tide mantle with foam crests, lifted
# blue hood, cobalt robe, navy legs. The hood's wave curls over to his RIGHT; against it, on his
# LEFT, the lantern hangs at shoulder height from a pilgrim's crook on his back, lit: the one
# focal prop. Cloth, leather and iron are materials of their own (names that contain the old
# ones, so recolour skins still find them). No joint has moved.
#
# Parts: torso, back (mantle + obi bow), head, arms, legs, cloth, prop (crook and lantern).
# The skeleton is the one scripts/characters/water_character.gd already drives (same names and
# joint positions, BONES below). That skeleton faces -y with its left on +x; the figure is built
# here facing +y like the other heroes and turned round at the end (H.turn_around).
import bpy, bmesh, os, sys
from math import sin, cos, pi, radians, sqrt, exp, atan2

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hero_lib as H
import hero_sides
from hero_lib import V, vk, smooth, lerp, Loft, Clay, Surf, Part, Rig, sheet, tube, gem, stud, plate

OUT = os.path.join(HERE, "..", "assets", "characters", "water", "water.glb")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NOEXPORT = "--noexport" in argv
PREVIEW = next((a for a in argv if not a.startswith("--")), "")
VARIANT = next((a.split("=")[1] for a in argv if a.startswith("--variant=")), "a")
OUT_OVERRIDE = next((a.split("=", 1)[1] for a in argv if a.startswith("--out=")), "")


def hx(r, g, b):
    return "#%02x%02x%02x" % (int(r * 255 + 0.5), int(g * 255 + 0.5), int(b * 255 + 0.5))


# the names are what the skins recolour (scripts/skins/skins.gd): keep them
PAL = {
    "robe_cobalt": hx(0.105, 0.300, 0.800),
    "hood_deep": hx(0.060, 0.125, 0.400),
    "under_navy": hx(0.050, 0.085, 0.240),
    "lining_navy": hx(0.088, 0.143, 0.418),
    "trim_foam": hx(0.900, 0.960, 0.945),
    "wrap_foam": hx(0.780, 0.860, 0.880),
    "sash_tide": hx(0.360, 0.660, 0.930),
    "mask_pearl": hx(0.970, 0.945, 0.900),
    "mask_line": hx(0.060, 0.140, 0.450),
    "accent_coral": hx(0.985, 0.430, 0.360),
    "pearl": hx(0.985, 0.930, 0.950),
    "skin": hx(0.560, 0.365, 0.265),
    "face_shadow": hx(0.030, 0.045, 0.120),
    "pearl_hot": hx(1.0, 0.97, 0.9),      # the lantern's light
    "eye_tide": hx(0.30, 0.86, 1.0),      # the light behind the mask's eyes, when they open
    "hood_deep_cloth": hx(0.165, 0.345, 0.740),     # the hood: a step lighter than it was
    "sash_tide_cloth": hx(0.500, 0.730, 0.930),     # the mantle: the lightest big shape, at the top
    "under_navy_leather": hx(0.095, 0.135, 0.290),  # obi, shoes
    "hood_deep_iron": hx(0.230, 0.300, 0.470),      # the crook and the lantern's caps
}

# (name, parent, joint position) as the game's skeleton has them: front is -y, his left is +x
BONES = [
    ('pelvis', None, (0.0, -0.0, 0.95)),
    ('c_obiL_0', 'pelvis', (0.022, 0.15, 1.085)),
    ('c_obiL_1', 'c_obiL_0', (0.0341, 0.1943, 0.9422)),
    ('c_obiL_2', 'c_obiL_1', (0.0463, 0.2385, 0.7994)),
    ('c_obiL_3', 'c_obiL_2', (0.0584, 0.2828, 0.6566)),
    ('c_obiL_4', 'c_obiL_3', (0.0706, 0.3271, 0.5138)),
    ('c_obiL_5', 'c_obiL_4', (0.0827, 0.3713, 0.371)),
    ('c_obiL_end', 'c_obiL_5', (0.0948, 0.4156, 0.2282)),
    ('c_obiR_0', 'pelvis', (-0.022, 0.15, 1.085)),
    ('c_obiR_1', 'c_obiR_0', (-0.0325, 0.1884, 0.9612)),
    ('c_obiR_2', 'c_obiR_1', (-0.043, 0.2267, 0.8375)),
    ('c_obiR_3', 'c_obiR_2', (-0.0536, 0.2651, 0.7137)),
    ('c_obiR_4', 'c_obiR_3', (-0.0641, 0.3035, 0.5899)),
    ('c_obiR_5', 'c_obiR_4', (-0.0746, 0.3418, 0.4662)),
    ('c_obiR_end', 'c_obiR_5', (-0.0851, 0.3802, 0.3424)),
    ('c_skirt0_0', 'pelvis', (-0.1356, -0.0935, 0.9673)),
    ('c_skirt0_1', 'c_skirt0_0', (-0.1613, -0.1061, 0.7717)),
    ('c_skirt0_2', 'c_skirt0_1', (-0.1956, -0.1278, 0.576)),
    ('c_skirt0_end', 'c_skirt0_2', (-0.2287, -0.1488, 0.3804)),
    ('c_skirt1_0', 'pelvis', (-0.1844, -0.0084, 0.9434)),
    ('c_skirt1_1', 'c_skirt1_0', (-0.2179, -0.01, 0.6944)),
    ('c_skirt1_2', 'c_skirt1_1', (-0.2616, -0.0125, 0.4454)),
    ('c_skirt1_end', 'c_skirt1_2', (-0.3022, -0.0149, 0.1965)),
    ('c_skirt2_0', 'pelvis', (-0.1556, 0.0875, 0.9359)),
    ('c_skirt2_1', 'c_skirt2_0', (-0.1851, 0.123, 0.6701)),
    ('c_skirt2_2', 'c_skirt2_1', (-0.2235, 0.1738, 0.4043)),
    ('c_skirt2_end', 'c_skirt2_2', (-0.2595, 0.2287, 0.1385)),
    ('c_skirt3_0', 'pelvis', (-0.0602, 0.1484, 0.9333)),
    ('c_skirt3_1', 'c_skirt3_0', (-0.0705, 0.2067, 0.6617)),
    ('c_skirt3_2', 'c_skirt3_1', (-0.0837, 0.2885, 0.3902)),
    ('c_skirt3_end', 'c_skirt3_2', (-0.0954, 0.3733, 0.1186)),
    ('c_skirt4_0', 'pelvis', (0.0605, 0.1492, 0.9333)),
    ('c_skirt4_1', 'c_skirt4_0', (0.0723, 0.2117, 0.6617)),
    ('c_skirt4_2', 'c_skirt4_1', (0.0879, 0.3025, 0.3902)),
    ('c_skirt4_end', 'c_skirt4_2', (0.1029, 0.4026, 0.1186)),
    ('c_skirt5_0', 'pelvis', (0.1547, 0.087, 0.9359)),
    ('c_skirt5_1', 'c_skirt5_0', (0.1809, 0.1203, 0.6701)),
    ('c_skirt5_2', 'c_skirt5_1', (0.2148, 0.1671, 0.4043)),
    ('c_skirt5_end', 'c_skirt5_2', (0.2455, 0.2166, 0.1385)),
    ('c_skirt6_0', 'pelvis', (0.1852, -0.0085, 0.9434)),
    ('c_skirt6_1', 'c_skirt6_0', (0.2222, -0.0102, 0.6944)),
    ('c_skirt6_2', 'c_skirt6_1', (0.2719, -0.0132, 0.4454)),
    ('c_skirt6_end', 'c_skirt6_2', (0.3214, -0.0162, 0.1965)),
    ('c_skirt7_0', 'pelvis', (0.1346, -0.0927, 0.9673)),
    ('c_skirt7_1', 'c_skirt7_0', (0.1558, -0.1023, 0.7717)),
    ('c_skirt7_2', 'c_skirt7_1', (0.1824, -0.1189, 0.576)),
    ('c_skirt7_end', 'c_skirt7_2', (0.2049, -0.1329, 0.3804)),
    ('c_tabard_0', 'pelvis', (0.0, -0.118, 1.05)),
    ('c_tabard_1', 'c_tabard_0', (0.0, -0.1362, 0.8676)),
    ('c_tabard_2', 'c_tabard_1', (0.0, -0.1545, 0.6852)),
    ('c_tabard_end', 'c_tabard_2', (0.0, -0.1727, 0.5027)),
    ('thigh_L', 'pelvis', (0.088, -0.0, 0.93)),
    ('shin_L', 'thigh_L', (0.092, -0.005, 0.5)),
    ('foot_L', 'shin_L', (0.095, 0.01, 0.095)),
    ('thigh_R', 'pelvis', (-0.088, -0.0, 0.93)),
    ('shin_R', 'thigh_R', (-0.092, -0.005, 0.5)),
    ('foot_R', 'shin_R', (-0.095, 0.01, 0.095)),
    ('torso', 'pelvis', (0.0, -0.0, 1.08)),
    ('head', 'torso', (0.0, 0.005, 1.545)),
    ('c_hoodL_0', 'head', (0.012, 0.215, 1.56)),
    ('c_hoodL_1', 'c_hoodL_0', (0.0181, 0.2273, 1.4374)),
    ('c_hoodL_2', 'c_hoodL_1', (0.0243, 0.2395, 1.3149)),
    ('c_hoodL_3', 'c_hoodL_2', (0.0304, 0.2518, 1.1923)),
    ('c_hoodL_4', 'c_hoodL_3', (0.0365, 0.264, 1.0697)),
    ('c_hoodL_5', 'c_hoodL_4', (0.0426, 0.2763, 0.9472)),
    ('c_hoodL_end', 'c_hoodL_5', (0.0488, 0.2885, 0.8246)),
    ('c_hoodR_0', 'head', (-0.012, 0.215, 1.56)),
    ('c_hoodR_1', 'c_hoodR_0', (-0.0171, 0.2253, 1.4573)),
    ('c_hoodR_2', 'c_hoodR_1', (-0.0223, 0.2355, 1.3546)),
    ('c_hoodR_3', 'c_hoodR_2', (-0.0274, 0.2458, 1.2519)),
    ('c_hoodR_4', 'c_hoodR_3', (-0.0325, 0.2561, 1.1492)),
    ('c_hoodR_5', 'c_hoodR_4', (-0.0377, 0.2663, 1.0465)),
    ('c_hoodR_end', 'c_hoodR_5', (-0.0428, 0.2766, 0.9438)),
    ('upperarm_L', 'torso', (0.185, -0.0, 1.445)),
    ('forearm_L', 'upperarm_L', (0.2773, -0.0, 1.1913)),
    ('c_tailL_0', 'forearm_L', (0.4135, 0.1314, 0.8229)),
    ('c_tailL_1', 'c_tailL_0', (0.4135, 0.1314, 0.7129)),
    ('c_tailL_2', 'c_tailL_1', (0.4135, 0.1314, 0.6029)),
    ('c_tailL_3', 'c_tailL_2', (0.4135, 0.1314, 0.4929)),
    ('c_tailL_end', 'c_tailL_3', (0.4135, 0.1314, 0.3829)),
    ('hand_L', 'forearm_L', (0.3629, -0.0, 0.9564)),
    ('upperarm_R', 'torso', (-0.185, -0.0, 1.445)),
    ('forearm_R', 'upperarm_R', (-0.2773, -0.0, 1.1913)),
    ('c_tailR_0', 'forearm_R', (-0.4135, 0.1314, 0.8229)),
    ('c_tailR_1', 'c_tailR_0', (-0.4135, 0.1314, 0.7129)),
    ('c_tailR_2', 'c_tailR_1', (-0.4135, 0.1314, 0.6029)),
    ('c_tailR_3', 'c_tailR_2', (-0.4135, 0.1314, 0.4929)),
    ('c_tailR_end', 'c_tailR_3', (-0.4135, 0.1314, 0.3829)),
    ('hand_R', 'forearm_R', (-0.3629, -0.0, 0.9564)),
]
# (bone's own up axis, bone's own z axis) at rest, in the game skeleton's frame: the character
# script reads these, so they are kept exactly as the first model had them
ORI = {
    'c_obiL_0': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiL_1': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiL_2': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiL_3': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiL_4': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiL_5': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiL_end': ((0.0809, 0.2951, -0.952), (0.0595, 0.952, 0.3002)),
    'c_obiR_0': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_obiR_1': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_obiR_2': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_obiR_3': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_obiR_4': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_obiR_5': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_obiR_end': ((-0.0809, 0.2951, -0.952), (-0.0595, 0.952, 0.3002)),
    'c_skirt0_0': ((-0.1301, -0.0636, -0.9895), (-0.1375, 0.9895, -0.0455)),
    'c_skirt0_1': ((-0.1713, -0.1087, -0.9792), (-0.1882, 0.9792, -0.0757)),
    'c_skirt0_2': ((-0.166, -0.1055, -0.9805), (-0.1819, 0.9805, -0.0746)),
    'c_skirt0_end': ((-0.166, -0.1055, -0.9805), (-0.1819, 0.9805, -0.0746)),
    'c_skirt1_0': ((-0.1333, -0.006, -0.9911), (-0.1329, 0.9911, 0.0119)),
    'c_skirt1_1': ((-0.1727, -0.0102, -0.9849), (-0.1719, 0.9849, 0.0199)),
    'c_skirt1_2': ((-0.1608, -0.0095, -0.9869), (-0.1602, 0.9869, 0.0166)),
    'c_skirt1_end': ((-0.1608, -0.0095, -0.9869), (-0.1602, 0.9869, 0.0166)),
    'c_skirt2_0': ((-0.1092, 0.1313, -0.9853), (-0.0951, 0.9853, 0.1419)),
    'c_skirt2_1': ((-0.1406, 0.186, -0.9724), (-0.1153, 0.9724, 0.2026)),
    'c_skirt2_2': ((-0.1313, 0.2005, -0.9709), (-0.1062, 0.9709, 0.2148)),
    'c_skirt2_end': ((-0.1313, 0.2005, -0.9709), (-0.1062, 0.9709, 0.2148)),
    'c_skirt3_0': ((-0.0373, 0.2099, -0.977), (-0.0302, 0.977, 0.2111)),
    'c_skirt3_1': ((-0.0465, 0.2879, -0.9565), (-0.0345, 0.9565, 0.2896)),
    'c_skirt3_2': ((-0.0409, 0.298, -0.9537), (-0.03, 0.9537, 0.2993)),
    'c_skirt3_end': ((-0.0409, 0.298, -0.9537), (-0.03, 0.9537, 0.2993)),
    'c_skirt4_0': ((0.0422, 0.2242, -0.9736), (0.0336, 0.9736, 0.2256)),
    'c_skirt4_1': ((0.0544, 0.3167, -0.947), (0.0392, 0.947, 0.3189)),
    'c_skirt4_2': ((0.052, 0.3454, -0.937), (0.0362, 0.937, 0.3474)),
    'c_skirt4_end': ((0.052, 0.3454, -0.937), (0.0362, 0.937, 0.3474)),
    'c_skirt5_0': ((0.0973, 0.1235, -0.9876), (0.0855, 0.9876, 0.1319)),
    'c_skirt5_1': ((0.1245, 0.1723, -0.9771), (0.1038, 0.9771, 0.1856)),
    'c_skirt5_2': ((0.1128, 0.1816, -0.9769), (0.0933, 0.9769, 0.1924)),
    'c_skirt5_end': ((0.1128, 0.1816, -0.9769), (0.0933, 0.9769, 0.1924)),
    'c_skirt6_0': ((0.1468, -0.0069, -0.9891), (0.1462, 0.9891, 0.0148)),
    'c_skirt6_1': ((0.1961, -0.0117, -0.9805), (0.1946, 0.9805, 0.0272)),
    'c_skirt6_2': ((0.1949, -0.0117, -0.9808), (0.1934, 0.9808, 0.0268)),
    'c_skirt6_end': ((0.1949, -0.0117, -0.9808), (0.1934, 0.9808, 0.0268)),
    'c_skirt7_0': ((0.1076, -0.0484, -0.993), (0.1123, 0.993, -0.0362)),
    'c_skirt7_1': ((0.1343, -0.0839, -0.9874), (0.1448, 0.9874, -0.0642)),
    'c_skirt7_2': ((0.1141, -0.0711, -0.9909), (0.1217, 0.9909, -0.0571)),
    'c_skirt7_end': ((0.1141, -0.0711, -0.9909), (0.1217, 0.9909, -0.0571)),
    'c_tabard_0': ((0.0, -0.0995, -0.995), (0.0, 0.995, -0.0995)),
    'c_tabard_1': ((0.0, -0.0995, -0.995), (0.0, 0.995, -0.0995)),
    'c_tabard_2': ((0.0, -0.0995, -0.995), (0.0, 0.995, -0.0995)),
    'c_tabard_end': ((0.0, -0.0995, -0.995), (0.0, 0.995, -0.0995)),
    'thigh_L': ((0.0093, -0.0116, -0.9999), (0.0094, 0.9999, -0.0115)),
    'shin_L': ((0.0074, 0.037, -0.9993), (0.0071, 0.9993, 0.0371)),
    'foot_L': ((0.0, -0.8805, -0.4741), (-0.0, 0.4741, -0.8805)),
    'thigh_R': ((-0.0093, -0.0116, -0.9999), (-0.0094, 0.9999, -0.0115)),
    'shin_R': ((-0.0074, 0.037, -0.9993), (-0.0071, 0.9993, 0.0371)),
    'foot_R': ((-0.0, -0.8805, -0.4741), (0.0, 0.4741, -0.8805)),
    'c_hoodL_0': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodL_1': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodL_2': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodL_3': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodL_4': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodL_5': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodL_end': ((0.0497, 0.0994, -0.9938), (0.0449, 0.9938, 0.1016)),
    'c_hoodR_0': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'c_hoodR_1': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'c_hoodR_2': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'c_hoodR_3': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'c_hoodR_4': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'c_hoodR_5': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'c_hoodR_end': ((-0.0497, 0.0994, -0.9938), (-0.0449, 0.9938, 0.1016)),
    'upperarm_L': ((0.342, -0.0, -0.9397), (0.3214, 0.9397, 0.117)),
    'forearm_L': ((0.342, -0.0, -0.9397), (0.3214, 0.9397, 0.117)),
    'c_tailL_0': ((0.0, 0.0, -1.0), (-0.0, 1.0, -0.0)),
    'c_tailL_1': ((0.0, -0.0, -1.0), (-0.0, 1.0, -0.0)),
    'c_tailL_2': ((0.0, -0.0, -1.0), (-0.0, 1.0, -0.0)),
    'c_tailL_3': ((0.0, -0.0, -1.0), (-0.0, 1.0, -0.0)),
    'c_tailL_end': ((0.0, -0.0, -1.0), (-0.0, 1.0, -0.0)),
    'hand_L': ((0.342, -0.0, -0.9397), (0.3214, 0.9397, 0.117)),
    'upperarm_R': ((-0.342, -0.0, -0.9397), (-0.3214, 0.9397, 0.117)),
    'forearm_R': ((-0.342, -0.0, -0.9397), (-0.3214, 0.9397, 0.117)),
    'c_tailR_0': ((-0.0, 0.0, -1.0), (0.0, 1.0, -0.0)),
    'c_tailR_1': ((-0.0, -0.0, -1.0), (0.0, 1.0, -0.0)),
    'c_tailR_2': ((-0.0, -0.0, -1.0), (0.0, 1.0, -0.0)),
    'c_tailR_3': ((-0.0, -0.0, -1.0), (0.0, 1.0, -0.0)),
    'c_tailR_end': ((-0.0, -0.0, -1.0), (0.0, 1.0, -0.0)),
    'hand_R': ((-0.342, -0.0, -0.9397), (-0.3214, 0.9397, 0.117)),
}
# ... and in the frame this file builds in (front +y, his right +x)
AT = {b[0]: V(-b[2][0], -b[2][1], b[2][2]) for b in BONES}
J_HEAD = AT["head"]
HEAD_SCALE = 1.16
HAND_SCALE = 1.25


def w_torso():
    return H.w_z([("pelvis", 0), ("torso", 1.08)], soft=[0, 0.07])


def chain_w(prefix, n, soft=0.06):
    """Weights along an existing chain c_<prefix>_0..n-1 (+ _end), by distance along it."""
    names = ["c_%s_%d" % (prefix, i) for i in range(n)]
    p0, p1 = AT[names[0]], AT["c_%s_end" % prefix]
    d = (p1 - p0).normalized()
    L = (p1 - p0).length
    cuts = [i / float(n) for i in range(1, n)]
    return H.w_chain(names, cuts, lambda co: H.clamp01((co - p0).dot(d) / L), soft=soft), p0, d, L


def ribbon(name, prefix, n, w0, w1, mat, lining, rim, tip_mat, face, th=0.012, nv=24, tail=0.06, band=None, tie=0.0):
    """A long sash on an existing chain: width w0 -> w1, ending in a drop-shaped point."""
    wfn, p0, d, L = chain_w(prefix, n)
    side = face.cross(d).normalized()

    def fn(u, v):
        w = lerp(w0, w1, v) * (1.0 if v < 0.86 else sqrt(max(1 - ((v - 0.86) / 0.14) ** 2, 0.0)) * 1.0 + 0.0)
        if tie:                # gathered at the top and drawn in to where it is tied
            w *= lerp(0.45, 1.0, smooth(0.0, 0.22, v))
        return p0 + d * ((L + tail) * v) + side * ((2 * u - 1) * w) + face * (0.012 * sin(v * 9.0) - tie * (1.0 - smooth(0.0, 0.24, v)))
    p = Part(name, wfn, line=0.55, ao=0.35)
    sheet(p, fn, 4, nv, mat, lining, rim, th, p0 - face,
          mat_fn=lambda u, v: tip_mat if v > 0.88 else (band if (band and 0.8 < v < 0.84) else None))
    return p, fn


def build():
    H.reset()
    H.make_materials(PAL, "")
    for name, parent, pos in BONES:
        Rig.bone(name, AT[name], parent)

    # ======================================================== TORSO
    H.group("torso")
    body = Clay(voxel=0.011, smooth_iters=6, tris=2800)
    body.loft([vk(0.82, 0.03, 0.03), vk(0.86, 0.118, 0.09, 0.104), vk(0.92, 0.142, 0.1, 0.12),
               vk(1.0, 0.126, 0.09, 0.1), vk(1.08, 0.104, 0.08, 0.078), vk(1.17, 0.114, 0.09, 0.082),
               vk(1.29, 0.14, 0.11, 0.094, y=0.004), vk(1.38, 0.158, 0.116, 0.1, y=0.005),
               vk(1.445, 0.154, 0.1, 0.096), vk(1.49, 0.104, 0.082, 0.086), vk(1.53, 0.05, 0.048, 0.052),
               vk(1.60, 0.044, 0.044, 0.046), vk(1.63, 0.03, 0.03)], "under_navy", sides=20, steps=4)
    for sx in (1, -1):
        body.ball(V(sx * 0.160, 0.0, 1.43), 0.055, "under_navy", squash=(1.0, 0.95, 0.9))
    torso_p = Part("torso", w_torso(), line=0.55)
    body.into(torso_p)
    TS = Surf(body)

    # wrap robe, left over right, foam piping on the edges
    z0, z1 = 1.04, 1.475

    def gap(z):
        return radians(2 + 30 * H.clamp01((z - 1.15) / 0.32) ** 1.3)

    def robe_fn(u, v):
        z = lerp(z0, z1, v)
        g = gap(z)
        a = pi / 2 + g + (2 * pi - 2 * g) * u
        return TS.hit(a, z, 0.015 + 0.004 * sin(pi * v))
    robe = Part("robe", w_torso(), line=0.6, paint=H.paint_add(
        H.paint_folds(7, 0.2, ztop=1.42, zbot=0.98, phase=0.9), lambda co: 0.18 * smooth(1.16, 1.08, co.z) * smooth(1.0, 1.08, co.z)))
    sheet(robe, robe_fn, 34, 12, "robe_cobalt", "lining_navy", "trim_foam", 0.014, V(0, 0, 1.3), relax=1)
    for side in (0.0, 1.0):
        pts = [robe_fn(side, v / 10.0) + V(0, 0.004, 0) for v in range(11)]
        tube(robe, pts, [0.0105] * 11, "trim_foam", sides=6, steps=2)
    # the obi: a broad band, a tide-blue cord over it, one coral bead at the front
    obi = Part("obi", w_torso(), line=0.5)
    H.surf_band(obi, TS, 1.075, 0.13, "under_navy_leather", th=0.02, off=0.008, sides=28, bevel=0.3)
    cord = Part("obi_cord", w_torso(), line=0.25)
    pts = [TS.hit(a * 2 * pi / 28, 1.075 + 0.014 * sin(a * 2 * pi / 28 * 3), 0.034) for a in range(29)]
    tube(cord, pts, [0.01] * 29, "sash_tide", sides=6, steps=1)
    bead = Part("obi_bead", w_torso(), line=0.3, ao=0.3)
    bead.merge(H.ball_bm(TS.hit(pi / 2, 1.075, 0.044), 0.026, "accent_coral"))

    # ======================================================== BACK: mantle of wave crests, the obi's bow
    H.group("back")
    NW = 7

    def mantle_fn(u, v):
        a = pi / 2 + radians(20) + (2 * pi - radians(40)) * u
        back = 0.5 - 0.5 * sin(a)
        rx = lerp(0.086, 0.325, v ** 0.72)         # (out fast, then down: a shoulder line, not a cone)
        ry = lerp(0.080, lerp(0.165, 0.206, back), v ** 0.8)
        crest = (0.5 + 0.5 * cos(u * NW * 2 * pi)) ** 0.6          # rounded lobes
        side = abs(cos(a)) ** 2                    # over the shoulders it stays up, then falls
        z = 1.535 - (0.2 + 0.10 * back) * v ** (1.35 + 1.05 * side) - 0.062 * v ** 2 * crest
        return V(rx * cos(a), -0.008 + ry * sin(a), z)

    def mantle_w(co):      # its sides ride up with the arms, part of the way
        k = 0.74 * smooth(0.15, 0.30, abs(co.x)) * smooth(1.50, 1.42, co.z)
        return {"torso": 1.0 - k, "upperarm_R" if co.x > 0 else "upperarm_L": k}

    # two layers of crests, the lower one peeping out between the lobes of the upper one: a dark
    # line under the pale mantle that keeps it off the robe
    def under_fn(u, v):
        a = pi / 2 + radians(26) + (2 * pi - radians(52)) * u
        back = 0.5 - 0.5 * sin(a)
        rx = lerp(0.12, 0.318, v ** 0.72)
        ry = lerp(0.11, lerp(0.155, 0.198, back), v ** 0.8)
        crest = (0.5 - 0.5 * cos(u * NW * 2 * pi)) ** 0.6
        z = 1.47 - (0.18 + 0.115 * back) * v ** (1.35 + 0.8 * abs(cos(a)) ** 2) - 0.055 * v ** 2 * crest
        return V(rx * cos(a), -0.008 + ry * sin(a), z)
    mun = Part("mantle_under", mantle_w, line=0.5, ao=0.6)
    sheet(mun, under_fn, NW * 5, 5, "hood_deep_cloth", "lining_navy", "hood_deep_cloth", 0.014, V(0, 0, 1.3))
    man = Part("mantle", mantle_w, line=0.65, ao=0.6, paint=H.paint_folds(NW, 0.2, ztop=1.5, zbot=1.2, phase=0.4))
    sheet(man, mantle_fn, NW * 6, 9, "sash_tide_cloth", "lining_navy", "trim_foam", 0.018, V(0, 0, 1.3),
          mat_fn=lambda u, v: "trim_foam" if v > 0.87 else None)
    cl = Part("mantle_clasp", "torso", line=0.3, ao=0.3)
    cl.merge(H.ball_bm(V(0, 0.122, 1.468), 0.024, "pearl"))
    # the bow: two fat loops and a knot
    bow = Clay(voxel=0.01, smooth_iters=4, tris=1400)
    BK = V(0, -0.135, 1.09)
    bow.ball(BK, 0.05, "trim_foam", squash=(1.0, 0.8, 1.1))
    for sx in (1, -1):
        bow.loft([(BK, 0.03, 0.03), (BK + V(sx * 0.08, -0.03, 0.04), 0.03, 0.065), (BK + V(sx * 0.17, -0.05, 0.05), 0.03, 0.075),
                  (BK + V(sx * 0.215, -0.045, 0.02), 0.02, 0.03)], "trim_foam", sides=10, steps=3, ref=V(0, 1, 0))
    bow_p = Part("bow", w_torso(), line=0.6, ao=0.6)
    bow.into(bow_p)

    # ======================================================== HEAD: hood and the pearl mask
    H.group("head")
    def hood_paint(co):
        # the cloth is twisted up into the wave: soft folds winding round the peak, and one where it is tied in
        tw = atan2(co.y + 0.07, co.x) + 7.0 * (co.z - 1.6)
        back = smooth(0.06, -0.02, co.y)
        return back * (0.34 * max(0.0, sin(tw * 2.0)) ** 5 * smooth(1.66, 1.80, co.z) + 0.3 * exp(-((co.z - 1.60) / 0.022) ** 2))
    head_p = Part("head", "head", line=0.6, scale=(J_HEAD, HEAD_SCALE), paint=hood_paint)
    HC = V(0, 0.012, 1.668)
    ha, hb, hc = 0.096, 0.11, 0.124
    hood = Clay(voxel=0.01, smooth_iters=5, tris=1900)
    hood.ball(V(0, -0.016, 1.675), 1.0, "hood_deep_cloth", squash=(0.131, 0.142, 0.154))
    hood.loft([vk(1.50, 0.085, 0.075), vk(1.55, 0.118, 0.104, y=-0.012), vk(1.62, 0.125, 0.125, y=-0.014)], "hood_deep_cloth", sides=14, steps=2)
    # the peak: a wave about to break. Broad where it leaves the crown, it leans back and to his left
    # as it rises, then curls over to his right, so the curl shows from behind and from the front.
    pk = 1.0 if VARIANT != "b" else 0.5
    PB = V(0, -0.05, 1.76)

    def pkv(x, y, z):
        return PB + V(x, y, z) * pk
    wave = Loft([(PB, 0.116, 0.096), (pkv(-0.022, -0.045, 0.085), 0.100, 0.082), (pkv(-0.036, -0.055, 0.165), 0.078, 0.064),
                 (pkv(-0.018, -0.045, 0.235), 0.056, 0.048), (pkv(0.034, -0.030, 0.268), 0.038, 0.034),
                 (pkv(0.084, -0.016, 0.246), 0.021, 0.021), (pkv(0.106, -0.008, 0.200), 0.004, 0.004)], ref=V(0, 1, 0))
    hood.loft(list(zip(wave.c, wave.rx, wave.rf)), "hood_deep_cloth", sides=12, steps=4, ref=V(0, 1, 0))
    # its foam: a pale ridge along the outside of the curl, thickest where it turns over, and three
    # drops thrown off the tip
    foam_p = Part("hood_crest", "head", line=0.45, ao=0.4, scale=(J_HEAD, HEAD_SCALE))
    ts = (0.5, 1.0, 1.6, 2.2, 2.8, 3.4, 4.0, 4.6, 5.2, 5.8)
    tube(foam_p, [wave.point(t_, pi, 0.0) for t_ in ts], [0.004, 0.012, 0.017, 0.021, 0.024, 0.024, 0.021, 0.016, 0.011, 0.004],
         "trim_foam", sides=8, steps=2)
    for dx, dz, r_ in ((0.030, 0.012, 0.0135), (0.052, -0.022, 0.010), (0.024, -0.044, 0.008)):
        foam_p.merge(H.ball_bm(wave.c[-1] + V(dx, 0.0, dz), r_, "trim_foam", sides=8))
    hood.into(head_p, lambda c: "face_shadow" if (c.y > 0.09 and abs(c.x) < 0.095 and 1.53 < c.z < 1.77) else None)

    def face_y(x, z, off):
        arg = 1 - (x / (ha + off)) ** 2 - (z / (hc + off)) ** 2
        y = (hb + off) * sqrt(max(arg, 0.10))
        y += 0.018 * exp(-(x / 0.02) ** 2) * exp(-((z + 0.02) / 0.04) ** 2)      # a soft nose
        y += 0.006 * exp(-((z - 0.04) / 0.02) ** 2)                               # brow
        return y

    def on_face(off):
        return lambda x, z, h: V(HC.x + x, HC.y + face_y(x, z, off) + h, HC.z + z)

    mask_p = Part("mask", "head", line=0.5, scale=(J_HEAD, HEAD_SCALE))
    zs = [-0.128, -0.105, -0.06, -0.01, 0.04, 0.08, 0.102]
    ws = [0.01, 0.048, 0.078, 0.09, 0.09, 0.074, 0.04]

    def mask_fn(u, v):
        z = H.catmull(zs, v * 6.0)
        w = H.catmull(ws, v * 6.0)
        x = (2 * u - 1) * w
        return V(HC.x + x, HC.y + face_y(x, z, 0.012), HC.z + z)
    sheet(mask_p, mask_fn, 14, 14, "mask_pearl", "face_shadow", "mask_pearl", 0.014, HC)
    marks = Part("mask_marks", "head", line=0.0, ao=0.2, scale=(J_HEAD, HEAD_SCALE))
    for sx in (1, -1):
        # closed eyes: two calm downward crescents, a lash flick at the outer end
        eye = [(0.018, 0.02), (0.034, 0.008), (0.054, 0.006), (0.072, 0.018), (0.082, 0.034), (0.07, 0.024), (0.054, 0.016), (0.034, 0.017)]
        plate(marks, [(sx * x, z) for x, z in (eye if sx > 0 else eye[::-1])], on_face(0.0125), 0.003, "mask_line", cuts=0)
        # ...and behind each lid an eye of light (scripts/characters/face.gd): shut to nothing at rest,
        # it opens when he works the water and stands wide in the ultimate
        etag = "R" if sx > 0 else "L"
        Rig.bone("eye_" + etag, J_HEAD + (on_face(0.0118)(sx * 0.05, 0.013, 0.0) - J_HEAD) * HEAD_SCALE, "head")
        ep = Part("mask_eye_" + etag, "eye_" + etag, line=0.0, ao=0.0, scale=(J_HEAD, HEAD_SCALE))
        iris = [(0.02, 0.013), (0.036, 0.032), (0.056, 0.036), (0.076, 0.026), (0.058, 0.012), (0.036, 0.010)]
        plate(ep, [(sx * x, z) for x, z in (iris if sx > 0 else iris[::-1])], on_face(0.0118), 0.003, "eye_tide", cuts=0)
        # a wave painted on each cheek
        wv = [(0.03, -0.05), (0.05, -0.04), (0.066, -0.048), (0.078, -0.036), (0.07, -0.056), (0.05, -0.052)]
        plate(marks, [(sx * x, z) for x, z in (wv if sx > 0 else wv[::-1])], on_face(0.0125), 0.003, "sash_tide", cuts=0)
    plate(marks, [(-0.012, -0.072), (0.0, -0.078), (0.012, -0.072), (0.0, -0.068)], on_face(0.0125), 0.003, "mask_line", cuts=0)
    bd = Part("mask_bead", "head", line=0.3, ao=0.2, scale=(J_HEAD, HEAD_SCALE))
    bd.merge(H.ball_bm(on_face(0.02)(0.0, 0.066, 0.0), 0.016, "accent_coral"))
    for k, z in enumerate((-0.14, -0.168, -0.19)):      # three pearls falling from the chin
        bd.merge(H.ball_bm(on_face(0.006)(0.0, -0.118, 0.0) + V(0, 0, z + 0.118), 0.012 - 0.002 * k, "pearl"))
    # hood rim: a foam edge framing the mask
    pts = [mask_fn(0.0, v) + V(-0.012, -0.024, 0) for v in (0.1, 0.3, 0.5, 0.7, 0.9)]
    pts += [mask_fn(u, 1.0) + V(0, -0.02, 0.02) for u in (0.25, 0.5, 0.75)]
    pts += [mask_fn(1.0, v) + V(0.012, -0.024, 0) for v in (0.9, 0.7, 0.5, 0.3, 0.1)]
    tube(head_p, pts, [0.014] + [0.02] * (len(pts) - 2) + [0.014], "trim_foam", sides=8, steps=3)

    # ======================================================== ARMS (bind pose: held a little out)
    H.group("arms")
    for sx, tag in ((1, "R"), (-1, "L")):
        SH, EL, WR = AT["upperarm_" + tag], AT["forearm_" + tag], AT["hand_" + tag]
        slope = (WR.x - SH.x) / (SH.z - WR.z)

        def ax(z, SH=SH, slope=slope):
            return SH.x + (SH.z - z) * slope
        w_arm = H.w_z([("forearm_" + tag, 0), ("upperarm_" + tag, EL.z)], soft=0.05)
        arm = Clay(voxel=0.009, smooth_iters=5, tris=1400)
        arm.loft([vk(1.485, 0.02, 0.02, x=ax(1.485)), vk(1.466, 0.032, 0.036, x=ax(1.466)), vk(1.425, 0.046, 0.052, x=ax(1.425)),
                  vk(1.35, 0.056, 0.06, x=ax(1.35)), vk(1.26, 0.048, 0.052, x=ax(1.26)), vk(EL.z, 0.043, 0.046, x=EL.x),
                  vk(1.12, 0.043, 0.046, x=ax(1.12)), vk(1.04, 0.036, 0.038, x=ax(1.04)), vk(0.975, 0.03, 0.032, x=ax(0.975)),
                  vk(0.95, 0.02, 0.02, x=ax(0.95))], "robe_cobalt", sides=14, steps=3)
        arm_p = Part("arm_" + tag, w_arm, line=0.55)
        arm.into(arm_p, lambda c: ("wrap_foam" if c.z < 1.06 else "under_navy") if c.z < 1.17 else None)

        # the great sleeve: opens wide at the wrist, its lower edge falling away into the tail
        def sleeve_fn(u, v, ax=ax, sx=sx):
            a = 2 * pi * u
            low = 0.5 - 0.5 * sin(a)             # 1 on the back/outer underside
            z = lerp(1.30, 1.0 - 0.12 * low, v)
            r = lerp(0.060, 0.122 + 0.056 * low, v ** 1.2)
            return V(ax(z) + r * cos(a), r * 1.15 * sin(a) - 0.035 * v * low, z)

        def sleeve_w(co, tag=tag, EL=EL):
            up = smooth(EL.z - 0.02, EL.z + 0.06, co.z)
            return {"upperarm_" + tag: up, "forearm_" + tag: 1 - up}
        sl = Part("sleeve_" + tag, sleeve_w, line=0.6, ao=0.6, paint=H.paint_add(
            H.paint_folds(5, 0.22, ztop=1.28, zbot=0.95, centre=V(ax(1.12), 0, 0), phase=0.5), lambda co: 0.14 * smooth(1.16, 1.28, co.z)))
        sheet(sl, sleeve_fn, 18, 7, "robe_cobalt", "lining_navy", "trim_foam", 0.014, V(ax(1.12), 0, 1.12), closed_u=True,
              mat_fn=lambda u, v: "trim_foam" if v > 0.86 else None)
        # sleeve tail: a long falling drop of cloth from the sleeve's back corner
        H.group("cloth")
        ribbon("sleeve_tail_" + tag, "tail" + tag, 4, 0.070, 0.056, "robe_cobalt", "hood_deep_cloth", "robe_cobalt", "trim_foam",
               V(sx * 0.4, -1, 0).normalized(), nv=14, tail=0.05)
        H.group("arms")
        top = AT["c_tail%s_0" % tag]
        jn = Part("sleeve_join_" + tag, "forearm_" + tag, line=0.55, ao=0.6)
        Loft([(top + V(-sx * 0.07, 0.07, 0.12), 0.03, 0.02), (top + V(-sx * 0.02, 0.02, 0.05), 0.06, 0.02), (top + V(0, 0, -0.02), 0.07, 0.016)],
             ref=V(sx * 0.4, -1, 0).normalized()).build(jn, "robe_cobalt", sides=8, steps=2)

        hj, hand_p = H.hand2(tag, WR, sx, "wrap_foam", "skin", scale=HAND_SCALE, curl=0.1, thick=0.9, line=0.4, length=1.1)
        bd2 = Part("wrist_bead_" + tag, "forearm_" + tag, line=0.3, ao=0.3)
        pts = [V(ax(0.985) + 0.04 * cos(a), 0.042 * sin(a), 0.985) for a in [i * 2 * pi / 10 for i in range(11)]]
        tube(bd2, pts, [0.009] * 11, "pearl", sides=6, steps=1)

    # ======================================================== LEGS
    H.group("legs")
    for sx, tag in ((1, "R"), (-1, "L")):
        HP, KN_, AN = AT["thigh_" + tag], AT["shin_" + tag], AT["foot_" + tag]
        X = KN_.x
        w_leg = H.w_z([("shin_" + tag, 0), ("thigh_" + tag, KN_.z)], soft=0.06)
        leg = Clay(voxel=0.01, smooth_iters=5, tris=2000)
        leg.loft([vk(0.99, 0.03, 0.03, x=X), vk(0.95, 0.076, 0.084, x=X), vk(0.88, 0.1, 0.106, 0.11, x=X + sx * 0.004),
                  vk(0.74, 0.094, 0.102, 0.1, x=X + sx * 0.004), vk(0.6, 0.08, 0.088, x=X), vk(0.5, 0.07, 0.076, 0.072, x=X),
                  vk(0.43, 0.072, 0.074, 0.08, x=X), vk(0.39, 0.064, 0.066, 0.072, x=X), vk(0.37, 0.03, 0.03, x=X)],
                 "under_navy", sides=16, steps=4)
        leg.loft([vk(0.41, 0.03, 0.03, x=X), vk(0.38, 0.05, 0.05, 0.06, x=X), vk(0.29, 0.048, 0.046, 0.06, x=X),
                  vk(0.18, 0.037, 0.039, 0.041, x=X), vk(0.12, 0.035, 0.037, x=X), vk(0.08, 0.02, 0.02, x=X)],
                 "wrap_foam", sides=14, steps=4)
        leg_p = Part("leg_" + tag, w_leg, line=0.6)
        leg.into(leg_p)
        SHL = Loft([vk(0.38, 0.05, 0.05, 0.06, x=X), vk(0.29, 0.048, 0.046, 0.06, x=X), vk(0.18, 0.037, 0.039, 0.041, x=X)])
        for z in (0.33, 0.26, 0.2):
            H.loft_band(leg_p, SHL, z - 0.007, z + 0.007, "sash_tide", th=0.005, sides=12, off=0.0)
        # soft boat-shaped shoes with a foam sole and an upturned prow
        ft = Clay(voxel=0.0075, smooth_iters=4, tris=1200)
        ft.loft([(V(X, -0.085, 0.06), 0.012, 0.012), (V(X, -0.068, 0.066), 0.038, 0.048), (V(X, -0.005, 0.086), 0.046, 0.072, 0.066),
                 (V(X, 0.065, 0.062), 0.052, 0.046, 0.044), (V(X, 0.135, 0.046), 0.054, 0.034, 0.03), (V(X, 0.195, 0.044), 0.04, 0.028, 0.024),
                 (V(X, 0.24, 0.06), 0.018, 0.018), (V(X, 0.252, 0.09), 0.003, 0.003)],
                "under_navy_leather", sides=14, steps=3, ref=V(0, 0, 1))
        ft_p = Part("foot_" + tag, "foot_" + tag, line=0.6)
        ft.into(ft_p, lambda c: "trim_foam" if c.z < 0.028 else ("wrap_foam" if c.z > 0.1 else None))

    # ======================================================== CLOTH
    H.group("cloth")
    # the robe's skirt: one cloth from hip to hip round the back, open at the front, a hem of
    # foam cut into wave lobes; hangs on the eight skirt chains
    order = [7, 6, 5, 4, 3, 2, 1, 0]
    tips = [0.40, 0.36, 0.33, 0.31, 0.31, 0.33, 0.36, 0.40]
    H.drape("skirt", ["c_skirt%d" % k for k in order], "pelvis", radians(125), radians(415), 1.035, tips,
            # a plain cobalt bell; the hem is a dark band with one thin line of foam, so the bottom
            # of the figure stays quiet under the pale mantle
            lambda a, v: (V(0, 0, 0), 0.194, 0.158), ("robe_cobalt", "lining_navy", "trim_foam", "hood_deep", "hood_deep"),
            th=0.02, notch=0.10, point=0.8, flare=0.62, top_in=0.36, back_shift=0.02, bands=(0.87, 0.94), suffix=["_0", "_1", "_2"],
            per=5, nv=14, ripple=0.05, line=0.6, ao=0.5, make_bones=False)

    # the tabard down the front: tide blue, a white wave and one coral bead
    wfn, p0, d, L = chain_w("tabard", 3)

    def tab_fn(u, v):
        x = (2 * u - 1) * (0.082 - 0.012 * v)
        k = 1.0 if v < 0.85 else sqrt(max(1 - ((v - 0.85) / 0.15) ** 2, 0.0))
        return p0 + V(0, 0.012, 0.02) + d * ((L + 0.06) * v) + V(x * k, -0.3 * x * x, 0)
    tb = Part("tabard", wfn, line=0.55, ao=0.5)
    sheet(tb, tab_fn, 6, 14, "sash_tide", "lining_navy", "trim_foam", 0.014, V(0, 0, 0.8),
          mat_fn=lambda u, v: "trim_foam" if (abs(2 * u - 1) > 0.72 or v > 0.9) else None)
    tbm = Part("tabard_marks", wfn, line=0.3, ao=0.3)
    c = tab_fn(0.5, 0.55)
    tbm.merge(H.ball_bm(c + V(0, 0.012, 0), 0.022, "accent_coral", squash=(1, 0.6, 1)))
    for k in (-1, 1):
        tbm.merge(H.ball_bm(c + V(0, 0.01, k * 0.06), 0.013, "pearl", squash=(1, 0.6, 1)))

    # the obi's sashes: two long ribbons from the bow
    for tag in ("L", "R"):
        ribbon("obi_sash_" + tag, "obi" + tag, 6, 0.058, 0.076, "wrap_foam", "sash_tide", "wrap_foam", "sash_tide", V(0, -1, -0.3).normalized(),
               nv=26, band="accent_coral")
        # hood streamers, from under the back of the hood
        ribbon("hood_streamer_" + tag, "hood" + tag, 6, 0.034, 0.048, "sash_tide", "trim_foam", "sash_tide", "trim_foam", V(0, -1, 0), nv=22, th=0.01, tie=0.085)

    H.group("head")
    HS = Surf(hood, centre=V(0, -0.012, 0))
    cordp = Part("hood_cord", "head", line=0.3, ao=0.4, scale=(J_HEAD, HEAD_SCALE))      # drawn in round the neck
    ring = [HS.hit(radians(270) + radians(125) * (i / 12.0 - 1.0), 1.572 + 0.02 * abs(i / 12.0 - 1.0), 0.004) for i in range(25)]
    tube(cordp, ring, [0.0105] * 25, "trim_foam", sides=6, steps=1)
    knot = Part("hood_knot", "head", line=0.4, ao=0.4)      # where the streamers are tied, at the nape
    knot.merge(H.ball_bm(V(0, -0.142, 1.560), 0.034, "trim_foam", squash=(1.25, 0.8, 0.9)))

    # ======================================================== PROP: the pilgrim's lantern on its crook
    # It used to sit at the hip, lost against the robe. The crook stands in the obi behind his left
    # shoulder, clear of the arm's swing, and curls outward like a small wave; the lantern hangs from
    # its end at the height of his jaw. --variant=c puts the same lantern back at the hip.
    H.group("prop")
    hip = VARIANT == "c"
    wl_ = "pelvis" if hip else "torso"
    CB, CK = V(-0.085, -0.150, 1.02), 0.88      # the crook shrinks toward its foot

    def cv(x, y, z):
        return CB + (V(x, y, z) - CB) * CK
    LC = V(-0.235, 0.05, 0.83) if hip else cv(-0.375, -0.285, 1.612)
    LK = 1.3 if hip else 1.25          # size of the lantern
    lp = Part("lantern", wl_, line=0.55, hard=0.002)

    def lv(r, z):
        return (LC + V(0, 0, z * LK), r * LK, r * LK)
    if hip:
        tube(lp, [V(-0.13, 0.07, 1.05), V(-0.19, 0.075, 1.0), LC + V(0, 0, 0.088 * LK)], [0.008] * 3, "sash_tide", sides=6, steps=3)
    else:
        crook = Part("crook", wl_, line=0.55)
        tube(crook, [cv(-0.085, -0.150, 1.02), cv(-0.120, -0.225, 1.17), cv(-0.160, -0.292, 1.36), cv(-0.195, -0.305, 1.58),
                     cv(-0.235, -0.300, 1.77), cv(-0.300, -0.292, 1.865), cv(-0.366, -0.286, 1.845), cv(-0.380, -0.285, 1.790)],
             [0.015, 0.0165, 0.0165, 0.016, 0.015, 0.014, 0.012, 0.007], "hood_deep_iron", sides=8, steps=3)
        for z_, c_ in ((1.36, cv(-0.160, -0.292, 1.36)), (1.58, cv(-0.195, -0.305, 1.58))):      # foam-white lashings
            tube(crook, [c_ + V(0, 0, -0.022), c_ + V(0, 0, 0.022)], [0.021, 0.021], "trim_foam", sides=8, steps=1)
        tube(lp, [cv(-0.379, -0.285, 1.795), LC + V(0, 0, 0.088 * LK)], [0.006, 0.006], "trim_foam", sides=6, steps=1)
    Loft([lv(0.012, 0.09), lv(0.05, 0.075), lv(0.058, 0.055), lv(0.03, 0.05)], ref=V(0, 1, 0)).build(lp, "hood_deep_iron", sides=8, steps=1)
    Loft([lv(0.03, -0.05), lv(0.05, -0.058), lv(0.04, -0.075), lv(0.01, -0.082)], ref=V(0, 1, 0)).build(lp, "hood_deep_iron", sides=8, steps=1)
    for i in range(4):
        a = i * pi / 2 + pi / 4
        tube(lp, [LC + V(0.046 * cos(a), 0.046 * sin(a), 0.055) * LK, LC + V(0.054 * cos(a), 0.054 * sin(a), 0.0) * LK,
                  LC + V(0.046 * cos(a), 0.046 * sin(a), -0.055) * LK], [0.007] * 3, "trim_foam", sides=5, steps=2)
    lg = Part("lantern_light", wl_, line=0.0, ao=0.0)
    lg.merge(H.ball_bm(LC, 0.043 * LK, "pearl_hot", squash=(1, 1, 1.15)))
    lb = Part("lantern_bead", wl_, line=0.3, ao=0.3)
    lb.merge(H.ball_bm(LC + V(0, 0, -0.1 * LK), 0.018, "accent_coral"))

    H.turn_around()
    Rig.ori = ORI


if __name__ == "__main__":
    build()
    out = None if NOEXPORT else (OUT_OVERRIDE or OUT)
    hero_sides.keep_apart()
    H.finish("Water", out)
    if PREVIEW:
        os.makedirs(PREVIEW, exist_ok=True)
        H.render_previews(PREVIEW, "water_" + VARIANT, views={"front": (0, -6.4, 1.1), "fl": (4.4, -4.6, 1.5), "side": (6.4, 0, 1.1),
                                                              "back": (-1.6, 6.2, 1.4), "br": (-4.6, 4.4, 1.5)})
