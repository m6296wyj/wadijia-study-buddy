"""3D 海底測試影片：光束、海底光紋、氣泡、浮游粒子、幾條魚，最後魚群排成愛心。

用法（不開視窗）：
  blender -b -P tool/ocean/ocean_scene.py -- --out /path/frames/ [--frame 300] [--res 50]
不給 --frame 就算整段動畫（PNG 序列），之後用 ffmpeg 接成影片。
魚和場景都用程式產生，不需要下載任何素材。
"""

import math
import random
import sys

import bmesh
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg(name, default=None):
    return argv[argv.index(name) + 1] if name in argv else default


OUT = arg("--out", "/tmp/ocean/")
ONE = arg("--frame")
RES = int(arg("--res", "100"))
FPS = 24
SECONDS = 15
FRAMES = FPS * SECONDS
random.seed(7)

# ---------- 清空 ----------
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.frame_start, sc.frame_end = 1, FRAMES
sc.render.fps = FPS


def set_engine():
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            return
        except TypeError:
            pass


set_engine()
ee = sc.eevee
for k, v in {
    "taa_render_samples": 48,
    "volumetric_start": 0.5,
    "volumetric_end": 45.0,
    "volumetric_tile_size": "4",
    "volumetric_samples": 64,
    "use_volumetric_shadows": True,
    "volumetric_shadow_samples": 32,
    "use_raytracing": True,
    "use_gtao": True,
    "use_volume_custom_range": True,
}.items():
    if hasattr(ee, k):
        try:
            setattr(ee, k, v)
        except Exception:
            pass

sc.render.resolution_x, sc.render.resolution_y = 1920, 1080
sc.render.resolution_percentage = RES
sc.render.image_settings.file_format = "PNG"
sc.render.filepath = OUT
try:
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
except Exception:
    pass


# ---------- 小工具 ----------
def mat(name, color, rough=0.5, metal=0.0, emit=None, emit_strength=0.0, alpha=1.0, coat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if coat and "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = coat
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = emit_strength
    if alpha < 1:
        b.inputs["Alpha"].default_value = alpha
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "BLENDED"
    return m


def link_obj(name, mesh):
    o = bpy.data.objects.new(name, mesh)
    sc.collection.objects.link(o)
    return o


def smooth(o):
    for p in o.data.polygons:
        p.use_smooth = True


# ---------- 世界：深藍水體 + 體積霧，讓光變成光束 ----------
w = bpy.data.worlds.new("Ocean")
sc.world = w
w.use_nodes = True
nt = w.node_tree
bg = nt.nodes["Background"]
bg.inputs["Color"].default_value = (0.005, 0.05, 0.11, 1)
bg.inputs["Strength"].default_value = 1.0
# 水體：一個大方塊裝滿會散射光的藍色霧，光束和遠處變藍都靠它
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 8, 4))
water = bpy.context.object
water.scale = (70, 70, 14)
wm = bpy.data.materials.new("Water")
wm.use_nodes = True
wn = wm.node_tree.nodes
wn.remove(wn["Principled BSDF"])
vol = wn.new("ShaderNodeVolumePrincipled")
vol.inputs["Color"].default_value = (0.12, 0.5, 0.8, 1)
vol.inputs["Density"].default_value = 0.06
vol.inputs["Anisotropy"].default_value = 0.55
vol.inputs["Absorption Color"].default_value = (0.15, 0.55, 0.8, 1)
wm.node_tree.links.new(vol.outputs["Volume"], wn["Material Output"].inputs["Volume"])
water.data.materials.append(wm)

# 陽光從水面斜照下來
bpy.ops.object.light_add(type="SUN", location=(0, 0, 20))
sun = bpy.context.object
sun.data.energy = 1.6
sun.data.color = (0.85, 0.97, 1.0)
sun.data.angle = math.radians(2)
sun.rotation_euler = (math.radians(18), math.radians(-12), 0)
if hasattr(sun.data, "volume_factor"):
    sun.data.volume_factor = 1.6
# 光束：幾盞從水面往下照的窄聚光燈，在水霧裡變成一道道光，緩慢搖晃
for i, (x, y) in enumerate([(-6, 6), (-2, 9), (1.5, 4), (5, 8), (8, 12), (-9, 13)]):
    bpy.ops.object.light_add(type="SPOT", location=(x, y, 11))
    sp = bpy.context.object
    sp.data.energy = random.uniform(28000, 40000)
    sp.data.color = (0.75, 0.95, 1.0)
    sp.data.spot_size = math.radians(random.uniform(7, 11))
    sp.data.spot_blend = 1.0
    sp.data.shadow_soft_size = 0.3
    if hasattr(sp.data, "volume_factor"):
        sp.data.volume_factor = 1.0
    base = (math.radians(12), math.radians(-8 + i * 2), 0)
    for f in (1, FRAMES // 2, FRAMES):
        k = math.sin(f / FRAMES * math.pi * 2 + i)
        sp.rotation_euler = (base[0] + math.radians(3) * k, base[1] + math.radians(2) * k, 0)
        sp.keyframe_insert("rotation_euler", frame=f)
# 柔和補光，避免背光面全黑
bpy.ops.object.light_add(type="AREA", location=(0, -10, 6))
fill = bpy.context.object
fill.data.energy = 300
fill.data.size = 12
fill.data.color = (0.5, 0.8, 1.0)
fill.rotation_euler = (math.radians(60), 0, 0)
if hasattr(fill.data, "volume_factor"):
    fill.data.volume_factor = 0.0

# ---------- 沙地 + 會流動的光紋 ----------
bpy.ops.mesh.primitive_grid_add(x_subdivisions=160, y_subdivisions=160, size=160, location=(0, 30, -2.2))
floor = bpy.context.object
tex = bpy.data.textures.new("dunes", "CLOUDS")
tex.noise_scale = 2.5
dm = floor.modifiers.new("disp", "DISPLACE")
dm.texture = tex
dm.strength = 0.6
smooth(floor)
fm = bpy.data.materials.new("Sand")
fm.use_nodes = True
n, l = fm.node_tree.nodes, fm.node_tree.links
bsdf = n["Principled BSDF"]
bsdf.inputs["Base Color"].default_value = (0.5, 0.45, 0.34, 1)
bsdf.inputs["Roughness"].default_value = 0.95
tc = n.new("ShaderNodeTexCoord")
vor = n.new("ShaderNodeTexVoronoi")
vor.voronoi_dimensions = "4D"
vor.feature = "DISTANCE_TO_EDGE"
vor.inputs["Scale"].default_value = 1.6
mr = n.new("ShaderNodeMapRange")
mr.inputs["From Min"].default_value = 0.0
mr.inputs["From Max"].default_value = 0.035
mr.inputs["To Min"].default_value = 0.3
mr.inputs["To Max"].default_value = 0.0
warp = n.new("ShaderNodeTexNoise")
warp.inputs["Scale"].default_value = 1.2
add = n.new("ShaderNodeVectorMath")
add.operation = "MULTIPLY_ADD"
add.inputs[1].default_value = (1.1, 1.1, 1.1)
l.new(warp.outputs["Color"], add.inputs[0])
l.new(tc.outputs["Object"], add.inputs[2])
l.new(add.outputs["Vector"], vor.inputs["Vector"])
l.new(vor.outputs["Distance"], mr.inputs["Value"])
l.new(mr.outputs["Result"], bsdf.inputs["Emission Strength"])
bsdf.inputs["Emission Color"].default_value = (0.55, 0.95, 1.0, 1)
wsock = vor.inputs["W"]
wsock.default_value = 0.0
wsock.keyframe_insert("default_value", frame=1)
wsock.default_value = 3.0
wsock.keyframe_insert("default_value", frame=FRAMES)
floor.data.materials.append(fm)

# ---------- 礁石、珊瑚、海草 ----------
rock_m = mat("Rock", (0.42, 0.38, 0.33), rough=0.9)
for i in range(9):
    x = random.uniform(-11, 11)
    y = random.uniform(3, 16)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=random.uniform(0.6, 1.8), location=(x, y, -2.2))
    r = bpy.context.object
    r.scale = (1.3, 1.0, random.uniform(0.5, 0.9))
    t = bpy.data.textures.new(f"rock{i}", "VORONOI")
    t.noise_scale = 0.6
    d = r.modifiers.new("d", "DISPLACE")
    d.texture = t
    d.strength = 0.35
    smooth(r)
    r.data.materials.append(rock_m)

coral_cols = [(0.95, 0.42, 0.45), (0.98, 0.62, 0.30), (0.75, 0.40, 0.85), (0.98, 0.80, 0.45)]
for i in range(14):
    x = random.uniform(-10, 10)
    y = random.uniform(2, 12)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=random.uniform(0.3, 0.7), location=(x, y, -1.9))
    c = bpy.context.object
    t = bpy.data.textures.new(f"coral{i}", "STUCCI")
    t.noise_scale = 0.15
    d = c.modifiers.new("d", "DISPLACE")
    d.texture = t
    d.strength = 0.25
    smooth(c)
    c.data.materials.append(mat(f"Coral{i}", random.choice(coral_cols), rough=0.6))

weed_m = mat("Weed", (0.12, 0.45, 0.22), rough=0.6)
for i in range(18):
    x = random.uniform(-12, 12)
    y = random.uniform(1, 14)
    h = random.uniform(1.5, 3.2)
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.06, depth=h, location=(x, y, -2.2 + h / 2))
    s = bpy.context.object
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.subdivide(number_cuts=12)
    bpy.ops.object.mode_set(mode="OBJECT")
    s.scale = (1, 3, 1)
    bend = s.modifiers.new("sway", "SIMPLE_DEFORM")
    bend.deform_method = "BEND"
    bend.deform_axis = "X"
    fc = bend.driver_add("angle")
    fc.driver.type = "SCRIPTED"
    fc.driver.expression = f"0.35*sin(frame/22+{i})"
    smooth(s)
    s.data.materials.append(weed_m)


# ---------- 魚：程式產生的精修造型（流線身體、半透明魚鰭、鱗片、漸層、大眼睛） ----------
def _profile(t):
    """t: 0 尾柄 .. 1 吻端。回傳 0..1 的身體粗細。"""
    if t >= 0.62:
        u = (t - 0.62) / 0.38
        return max(0.0, math.sqrt(max(0.0, 1 - u ** 2.2)))
    return 0.16 + 0.84 * math.sin(t / 0.62 * math.pi / 2) ** 1.3


def _fan(bm, mat_i, root, pts):
    """從 root 往外的一片扇形鰭，pts 是外緣點。"""
    rv = bm.verts.new(root)
    ov = [bm.verts.new(p) for p in pts]
    for a, b in zip(ov, ov[1:]):
        f = bm.faces.new((rv, a, b))
        f.material_index = mat_i


def _strip(bm, mat_i, base, tip):
    """沿著身體的一條鰭：base 是貼著身體的點，tip 是外緣點。"""
    bv = [bm.verts.new(p) for p in base]
    tv = [bm.verts.new(p) for p in tip]
    for i in range(len(bv) - 1):
        f = bm.faces.new((bv[i], bv[i + 1], tv[i + 1], tv[i]))
        f.material_index = mat_i


def fish_mesh(name, H=0.42, W=0.17, tail_fork=0.35, dorsal=0.22):
    """頭朝 +X，長度約 1.4。材質：0 身體、1 魚鰭、2 尾鰭。"""
    bm = bmesh.new()
    NX, NR = 56, 36
    rings = []
    for i in range(NX + 1):
        t = i / NX
        x = (t - 0.5) * 1.25
        f = _profile(t)
        zc = 0.04 * math.sin(t * math.pi)  # 背部微拱
        ring = []
        if f < 1e-3:
            ring = [bm.verts.new((x, 0, zc))]
        else:
            for j in range(NR):
                a = 2 * math.pi * j / NR
                z = math.cos(a) * H * f
                # 腹部比背部圓一點
                z *= 0.92 if z < 0 else 1.0
                ring.append(bm.verts.new((x, math.sin(a) * W * f, zc + z)))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        if len(r1) == 1:
            for j in range(NR):
                bm.faces.new((r0[j], r0[(j + 1) % NR], r1[0]))
        else:
            for j in range(NR):
                bm.faces.new((r0[j], r0[(j + 1) % NR], r1[(j + 1) % NR], r1[j]))
    bm.faces.new(list(reversed(rings[0])))

    xt = -0.625  # 尾柄
    ht = H * _profile(0.0)
    # 尾鰭：分岔的扇形
    pts = []
    for k in range(25):
        th = math.radians(-55 + 110 * k / 24)
        r = 0.42 * (1 - tail_fork + tail_fork * (abs(th) / math.radians(55)) ** 1.6)
        pts.append((xt - math.cos(th) * r, 0, math.sin(th) * r * 1.05))
    _fan(bm, 2, (xt + 0.03, 0, 0), pts)

    def top(t):
        return 0.04 * math.sin(t * math.pi) + H * _profile(t) * 0.97

    # 背鰭
    ts = [0.22 + 0.4 * k / 16 for k in range(17)]
    base = [((t - 0.5) * 1.25, 0, top(t)) for t in ts]
    tip = [((t - 0.5) * 1.25 - 0.06, 0, top(t) + dorsal * math.sin((t - 0.22) / 0.4 * math.pi) ** 0.7) for t in ts]
    _strip(bm, 1, base, tip)
    # 臀鰭
    ts = [0.15 + 0.25 * k / 10 for k in range(11)]
    base = [((t - 0.5) * 1.25, 0, -H * _profile(t) * 0.88) for t in ts]
    tip = [((t - 0.5) * 1.25 - 0.05, 0, -H * _profile(t) * 0.88 - 0.13 * math.sin((t - 0.15) / 0.25 * math.pi)) for t in ts]
    _strip(bm, 1, base, tip)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    return me


def skin_material(name, stops, back=0.65, belly=1.25, rough=0.3, metal=0.0):
    """沿身體前後上色（色帶），再加背深腹淺、細小鱗片凹凸和一層亮面。"""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n["Principled BSDF"]
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    for k, v in (("Coat Weight", 0.7), ("Coat Roughness", 0.08), ("Subsurface Weight", 0.12), ("Sheen Weight", 0.2)):
        if k in b.inputs:
            b.inputs[k].default_value = v
    tc = n.new("ShaderNodeTexCoord")
    sep = n.new("ShaderNodeSeparateXYZ")
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "EASE"
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = stops[0][0], (*stops[0][1], 1)
    els[1].position, els[1].color = stops[1][0], (*stops[1][1], 1)
    for pos, col in stops[2:]:
        e = els.new(pos)
        e.color = (*col, 1)
    l.new(tc.outputs["Generated"], sep.inputs["Vector"])
    l.new(sep.outputs["X"], ramp.inputs["Fac"])
    # 背深腹淺
    shade = n.new("ShaderNodeMapRange")
    shade.inputs["From Min"].default_value = 0.0
    shade.inputs["From Max"].default_value = 1.0
    shade.inputs["To Min"].default_value = belly
    shade.inputs["To Max"].default_value = back
    l.new(sep.outputs["Z"], shade.inputs["Value"])
    mul = n.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    l.new(ramp.outputs["Color"], mul.inputs[6])
    l.new(shade.outputs["Result"], mul.inputs[7])
    l.new(mul.outputs[2], b.inputs["Base Color"])
    # 鱗片
    sv = n.new("ShaderNodeTexVoronoi")
    sv.inputs["Scale"].default_value = 70.0
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.12
    bump.inputs["Distance"].default_value = 0.01
    l.new(tc.outputs["Object"], sv.inputs["Vector"])
    l.new(sv.outputs["Distance"], bump.inputs["Height"])
    l.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


def fin_material(name, color, edge=None, alpha=0.9):
    """半透明魚鰭，有一條條鰭條的紋路，邊緣可加深色。"""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n["Principled BSDF"]
    b.inputs["Roughness"].default_value = 0.35
    if "Subsurface Weight" in b.inputs:
        b.inputs["Subsurface Weight"].default_value = 0.3
    if hasattr(m, "surface_render_method"):
        m.surface_render_method = "BLENDED"
    tc = n.new("ShaderNodeTexCoord")
    wave = n.new("ShaderNodeTexWave")
    wave.wave_type = "RINGS"
    wave.inputs["Scale"].default_value = 9.0
    wave.inputs["Distortion"].default_value = 0.6
    l.new(tc.outputs["Object"], wave.inputs["Vector"])
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs[6].default_value = (*color, 1)
    mix.inputs[7].default_value = (*(edge or tuple(c * 0.6 for c in color)), 1)
    soft = n.new("ShaderNodeMath")
    soft.operation = "MULTIPLY"
    soft.inputs[1].default_value = 0.28  # 鰭條紋路淡淡的就好
    l.new(wave.outputs["Fac"], soft.inputs[0])
    l.new(soft.outputs[0], mix.inputs["Factor"])
    l.new(mix.outputs[2], b.inputs["Base Color"])
    # 光透過薄薄的鰭會微微發亮
    l.new(mix.outputs[2], b.inputs["Emission Color"])
    b.inputs["Emission Strength"].default_value = 0.45
    b.inputs["Alpha"].default_value = alpha
    return m


EYE_W = mat("EyeWhite", (0.95, 0.95, 0.93), rough=0.15, coat=1.0)
EYE_P = mat("EyePupil", (0.005, 0.005, 0.01), rough=0.05, coat=1.0)
EYE_H = mat("EyeHi", (1, 1, 1), emit=(1, 1, 1), emit_strength=6.0)

ORANGE, WHITE, BLACK = (1.0, 0.36, 0.05), (0.98, 0.98, 0.96), (0.02, 0.02, 0.02)
BLUE, YELLOW = (0.04, 0.2, 0.9), (1.0, 0.78, 0.04)
# 色帶從尾（0）到頭（1）
SPECIES = {
    "clown": dict(
        skin=[(0.0, ORANGE), (0.19, ORANGE), (0.205, BLACK), (0.22, WHITE), (0.3, WHITE), (0.315, BLACK), (0.33, ORANGE),
              (0.47, ORANGE), (0.485, BLACK), (0.5, WHITE), (0.6, WHITE), (0.615, BLACK), (0.63, ORANGE),
              (0.76, ORANGE), (0.775, BLACK), (0.79, WHITE), (0.84, WHITE), (0.855, BLACK), (0.87, ORANGE)],
        fin=(1.0, 0.42, 0.08), fin_edge=BLACK, tail=(1.0, 0.42, 0.08), H=0.4, W=0.2, fork=0.05, dorsal=0.2),
    "tang": dict(
        skin=[(0.0, BLUE), (0.5, BLUE), (0.75, (0.06, 0.28, 0.95)), (1.0, (0.1, 0.35, 0.98))],
        fin=(0.05, 0.15, 0.6), fin_edge=BLACK, tail=YELLOW, H=0.48, W=0.14, fork=0.25, dorsal=0.18),
    "yellow": dict(
        skin=[(0.0, YELLOW), (1.0, (1.0, 0.86, 0.2))],
        fin=(1.0, 0.82, 0.15), fin_edge=(1.0, 0.95, 0.6), tail=(1.0, 0.85, 0.2), H=0.55, W=0.12, fork=0.1, dorsal=0.3),
    "small": dict(
        skin=[(0.0, (0.25, 0.55, 0.9)), (0.5, (0.55, 0.8, 0.98)), (1.0, (0.75, 0.9, 1.0))],
        fin=(0.6, 0.85, 1.0), fin_edge=(0.85, 0.95, 1.0), tail=(0.5, 0.8, 1.0), H=0.3, W=0.13, fork=0.45, dorsal=0.12,
        metal=0.55, back=0.55, belly=1.35),
}
_CACHE = {}


def make_fish(name, species, size, phase, speed=6.0):
    sp = SPECIES[species]
    if species not in _CACHE:
        me = fish_mesh(species, H=sp["H"], W=sp["W"], tail_fork=sp["fork"], dorsal=sp["dorsal"])
        me.materials.append(skin_material(species + "Skin", sp["skin"], back=sp.get("back", 0.65), belly=sp.get("belly", 1.25), metal=sp.get("metal", 0.0)))
        me.materials.append(fin_material(species + "Fin", sp["fin"], sp["fin_edge"]))
        me.materials.append(fin_material(species + "Tail", sp["tail"], sp["fin_edge"], alpha=0.95))
        _CACHE[species] = me
    o = link_obj(name, _CACHE[species])
    o.scale = (size, size, size)
    o.rotation_mode = "XYZ"
    sw = o.modifiers.new("swim", "SIMPLE_DEFORM")
    sw.deform_method = "BEND"
    sw.deform_axis = "Z"
    fc = sw.driver_add("angle")
    fc.driver.type = "SCRIPTED"
    fc.driver.expression = f"0.45*sin(frame/{speed:.2f}+{phase:.2f})"
    # 大眼睛：白眼球 + 黑瞳孔 + 小亮點
    t = 0.85
    ex = (t - 0.5) * 1.25
    ey = sp["W"] * _profile(t) * 0.92
    ez = 0.04 * math.sin(t * math.pi) + sp["H"] * _profile(t) * 0.25
    for s in (1, -1):
        for part, r, off, m in (("w", 0.085, 0.0, EYE_W), ("p", 0.058, 0.035, EYE_P), ("h", 0.018, 0.085, EYE_H)):
            key = f"eye_{part}"
            if key not in _CACHE:
                me = bpy.data.meshes.new(key)
                bm = bmesh.new()
                bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=1)
                bm.to_mesh(me)
                bm.free()
                for p in me.polygons:
                    p.use_smooth = True
                me.materials.append(m)
                _CACHE[key] = me
            e = link_obj(f"{name}_{part}{s}", _CACHE[key])
            e.parent = o
            e.scale = (r, r * 0.55 if part != "h" else r, r)
            hx = 0.02 if part == "h" else 0.0
            hz = 0.03 if part == "h" else 0.0
            e.location = (ex + hx, s * (ey + off), ez + hz)
    return o


def ease(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def keyframe_path(o, pts):
    """依每格位置算出朝向（往前游的方向），打關鍵格。"""
    prev_yaw = None
    for f, p in enumerate(pts, start=1):
        q = pts[min(f, len(pts) - 1)]
        d = q - p if f < len(pts) else p - pts[f - 2]
        yaw = math.atan2(d.y, d.x)
        if prev_yaw is not None:
            while yaw - prev_yaw > math.pi:
                yaw -= 2 * math.pi
            while yaw - prev_yaw < -math.pi:
                yaw += 2 * math.pi
        prev_yaw = yaw
        pitch = math.atan2(d.z, math.hypot(d.x, d.y) + 1e-6)
        o.location = p
        o.rotation_euler = (0, -pitch * 0.8, yaw)
        o.keyframe_insert("location", frame=f)
        o.keyframe_insert("rotation_euler", frame=f)


# 主角魚：慢慢繞圈
HEROES = [
    ("clown", 1.3, (0.0, 3.0, 1.2), 5.5, 2.2, 0.9, 0.35),
    ("clown", 1.1, (-2.5, 5.0, 0.4), 4.0, 2.8, 0.7, 0.55),
    ("tang", 1.6, (2.0, 7.0, 2.0), 6.5, 3.0, 1.1, 0.25),
    ("yellow", 1.2, (-1.0, 9.0, 2.8), 7.0, 2.0, 0.8, 0.3),
    ("tang", 1.3, (3.5, 4.0, 0.0), 4.5, 2.5, 0.6, 0.45),
]
for i, (sp, size, c, ax, ay, az, w_) in enumerate(HEROES):
    o = make_fish(f"hero{i}", sp, size, phase=i * 1.7, speed=5.0 + i * 0.4)
    ph = i * 1.3
    pts = []
    for f in range(FRAMES):
        t = f / FPS * w_ + ph
        pts.append(Vector((c[0] + ax * math.sin(t), c[1] + ay * math.sin(2 * t) * 0.5, c[2] + az * math.sin(t * 1.3 + ph))))
    keyframe_path(o, pts)

# 魚群：先成群游過，後半段聚成愛心，然後沿著愛心慢慢繞
N = 46
HEART_C = Vector((0.0, 1.0, 1.6))
HEART_S = 0.165


def heart(u):
    x = 16 * math.sin(u) ** 3
    z = 13 * math.cos(u) - 5 * math.cos(2 * u) - 2 * math.cos(3 * u) - math.cos(4 * u)
    return HEART_C + Vector((x * HEART_S, 0, z * HEART_S))


F_GATHER, F_FORMED = int(FRAMES * 0.55), int(FRAMES * 0.78)
for i in range(N):
    o = make_fish(f"school{i}", "small", 0.42, phase=random.uniform(0, 6), speed=3.2)
    off = Vector((random.gauss(0, 1.1), random.gauss(0, 0.9), random.gauss(0, 0.6)))
    u0 = 2 * math.pi * i / N
    pts = []
    for f in range(FRAMES):
        s = f / FPS
        # 魚群中心由左往右蜿蜒
        cen = Vector((-9 + 13 * (f / F_GATHER), 4.5 - 2.5 * (f / F_GATHER), 2.2 + 0.6 * math.sin(s * 0.8)))
        wob = Vector((0.25 * math.sin(s * 2 + i), 0.25 * math.cos(s * 1.7 + i), 0.15 * math.sin(s * 2.3 + i * 0.5)))
        school = cen + off + wob
        u = u0 + max(0, f - F_FORMED) / FPS * 0.35
        target = heart(u) + Vector((0, 0.05 * math.sin(s * 2 + i), 0))
        k = ease((f - F_GATHER) / (F_FORMED - F_GATHER))
        pts.append(school.lerp(target, k))
    keyframe_path(o, pts)

# ---------- 氣泡 ----------
bub_m = mat("Bubble", (0.9, 0.97, 1.0), rough=0.0, emit=(0.8, 0.95, 1.0), emit_strength=0.6, alpha=0.35, coat=1.0)
bub_me = bpy.data.meshes.new("bub")
bm = bmesh.new()
bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=16, radius=1)
bm.to_mesh(bub_me)
bm.free()
bub_me.materials.append(bub_m)
for v in bub_me.polygons:
    v.use_smooth = True
for i in range(36):
    o = link_obj(f"bubble{i}", bub_me)
    r = random.uniform(0.03, 0.09)
    o.scale = (r, r, r)
    bx, by = random.choice([(-6, 6), (5, 8), (-2, 11)])
    bx += random.uniform(-0.4, 0.4)
    start = random.uniform(0, 1)
    sp = random.uniform(0.12, 0.2)
    for f in range(1, FRAMES + 1, 2):
        z = -2.0 + ((start + f / FRAMES * sp * 15) % 1.0) * 9
        o.location = (bx + 0.15 * math.sin(f / 7 + i), by + 0.1 * math.cos(f / 9 + i), z)
        o.keyframe_insert("location", frame=f)

# ---------- 浮游粒子：整團慢慢漂 ----------
drift = bpy.data.objects.new("drift", None)
sc.collection.objects.link(drift)
spec_m = mat("Speck", (0.8, 0.95, 1.0), emit=(0.7, 0.95, 1.0), emit_strength=2.0)
spec_me = bpy.data.meshes.new("speck")
bm = bmesh.new()
bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1)
bm.to_mesh(spec_me)
bm.free()
spec_me.materials.append(spec_m)
for i in range(260):
    o = link_obj(f"speck{i}", spec_me)
    r = random.uniform(0.008, 0.02)
    o.scale = (r, r, r)
    o.location = (random.uniform(-12, 12), random.uniform(-8, 14), random.uniform(-2, 6))
    o.parent = drift
drift.location = (0, 0, 0)
drift.keyframe_insert("location", frame=1)
drift.location = (1.2, 0.5, 0.6)
drift.keyframe_insert("location", frame=FRAMES)

# ---------- 攝影機：緩慢推近，淺景深 ----------
target = bpy.data.objects.new("target", None)
sc.collection.objects.link(target)
target.location = (0, 2.5, 1.3)
cam_d = bpy.data.cameras.new("cam")
cam_d.lens = 32
cam_d.dof.use_dof = True
cam_d.dof.focus_object = target
cam_d.dof.aperture_fstop = 3.2
cam = bpy.data.objects.new("cam", cam_d)
sc.collection.objects.link(cam)
sc.camera = cam
tr = cam.constraints.new("TRACK_TO")
tr.target = target
tr.track_axis = "TRACK_NEGATIVE_Z"
tr.up_axis = "UP_Y"
cam.location = (-1.0, -12.5, 1.0)
cam.keyframe_insert("location", frame=1)
cam.location = (0.4, -10.0, 1.6)
cam.keyframe_insert("location", frame=FRAMES)

# 所有關鍵格改成線性前的平滑（預設 Bezier 即可），開始算圖
if ONE:
    sc.frame_set(int(ONE))
    sc.render.filepath = OUT.rstrip("/") + f"/still_{int(ONE):04d}.png"
    bpy.ops.render.render(write_still=True)
else:
    bpy.ops.render.render(animation=True)
