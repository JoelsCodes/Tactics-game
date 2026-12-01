class_name LayeredFx
extends RefCounted
## Layered skill effects (owner, Dec 1 2026: "look into how to make [skill animations] look better", then "do all now" after the fire trial).
## Where the classic EffectLibrary plays one flat six-frame card per piece, a layered effect is built from several parts that touch the world:
##
##   charge   motes drawn in to the caster, a glow growing in the hands, a light that brightens the caster and the ground, a ring at the feet
##   fly      the sheet's projectile, carrying its own light (it lights the tiles it passes) and shedding motes
##   impact   a light flash on the target and its neighbours, a 3D column (a cone of flowing noise), a shockwave ring on the ground, debris
##            thrown out, smoke or mist, lingering motes, and a mark on the tiles that fades
##
## Each look (data/effect_looks.json gives the colours and the mote texture) has a STYLE here for how its parts behave: fire sparks fall, holy
## motes rise, void motes are pulled in, lightning's light flickers. The sheet's painted strips still play inside the layers. Heals and buffs keep
## the classic aura. `enabled` switches the whole thing off (tests/fire_fx_shot.tscn records old against new).

static var enabled := true

const STYLE := {
	"fire": {"debris": "fall", "smoke": [0.22, 0.2, 0.2, 0.55], "mark": "scorch", "column": 1.0, "scroll": 1.6},
	"ice": {"debris": "fall", "smoke": [0.85, 0.93, 1.0, 0.4], "mark": "frost", "column": 0.85, "scroll": 0.45},
	"spark": {"debris": "burst", "mark": "scorch_faint", "column": 0.75, "scroll": 4.5, "flicker": true},
	"holy": {"debris": "rise", "mark": "glow", "column": 1.35, "scroll": 1.0},
	"water": {"debris": "fall", "smoke": [0.75, 0.88, 1.0, 0.35], "mark": "wet", "column": 0.9, "scroll": 1.3},
	"wind": {"debris": "swirl", "smoke": [0.88, 1.0, 0.95, 0.25], "column": 1.1, "scroll": 2.8},
	"poison": {"debris": "bubble", "smoke": [0.45, 0.62, 0.1, 0.5], "mark": "puddle", "column": 0.8, "scroll": 0.7},
	"void": {"debris": "inward", "smoke": [0.16, 0.04, 0.26, 0.6], "mark": "dark", "column": 1.1, "scroll": -1.2},
}

static var _shader: Shader
static var _noise: Texture2D
static var _marks := {}


static func uses(look: String) -> bool:
	return enabled and STYLE.has(look)


static func _style(look: String) -> Dictionary:
	return STYLE.get(look, STYLE.fire)


static func _c(look: String, key: String) -> Color:
	return EffectLibrary.color(EffectLibrary.look(look), key)


# ---------- the three moments ----------

## The cast gathering at a caster standing at `at`, for `secs`.
static func charge(parent: Node3D, look: String, at: Vector3, secs := 0.5) -> void:
	if not _ok(parent):
		return
	var hands := at + Vector3(0, 0.75, 0)
	var light := _light(parent, hands, _c(look, "glow"), 0.0, 2.6)
	var tl := light.create_tween()
	tl.tween_property(light, "light_energy", 3.0, secs).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tl.tween_property(light, "light_energy", 0.0, 0.25)
	tl.tween_callback(light.queue_free)
	var ps := _motes(parent, look, 40, 0.45)
	ps.global_position = hands
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	ps.emission_sphere_radius = 0.95
	ps.initial_velocity_min = 0.0
	ps.initial_velocity_max = 0.0
	ps.radial_accel_min = -9.0
	ps.radial_accel_max = -6.0
	ps.gravity = Vector3.ZERO
	ps.one_shot = false
	ps.emitting = true
	_stop_after(ps, secs * 0.85, 0.6)
	var core := _glow(parent, hands, _c(look, "glow"), 0.05)
	var tc := core.create_tween()
	tc.tween_property(core, "scale", Vector3.ONE * 9.0, secs).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tc.tween_property(core, "scale", Vector3.ONE * 14.0, 0.06)
	tc.tween_property(core, "transparency", 1.0, 0.12)
	tc.tween_callback(core.queue_free)
	_shockwave(parent, look, at, 0.9, 0.55, 0.6)


## The projectile flying from `from` to `to`; returns when it arrives.
static func fly(parent: Node3D, look: String, from: Vector3, to: Vector3) -> void:
	if not _ok(parent):
		return
	var carrier := Node3D.new()
	parent.add_child(carrier)
	carrier.global_position = from
	var light := _light(carrier, Vector3.ZERO, _c(look, "glow"), 2.6, 3.0, true)
	var trail := _motes(carrier, look, 48, 0.55)
	trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 0.12
	trail.direction = Vector3.UP
	trail.spread = 180.0
	trail.initial_velocity_min = 0.2
	trail.initial_velocity_max = 0.8
	trail.gravity = _debris_gravity(look) * 0.4
	trail.one_shot = false
	trail.emitting = true
	var secs := clampf(from.distance_to(to) / maxf(float(EffectLibrary.look(look).get("projectile_speed", 10.0)), 1.0), 0.1, 0.6)
	var tw := carrier.create_tween()
	tw.tween_property(carrier, "global_position", to, secs)
	EffectLibrary.projectile(parent, look, from, to)  # the sheet's projectile rides the same path in the same time (not awaited: the tween is the clock)
	await tw.finished
	trail.emitting = false
	light.visible = false
	_free_later(carrier, 0.7)


## The blast at `at` (the target's feet); `size` 1 for one target, larger for an area.
static func impact(parent: Node3D, look: String, at: Vector3, size := 1.0) -> void:
	if not _ok(parent):
		return
	var st := _style(look)
	var mid := at + Vector3(0, 0.6, 0)
	# 1 the light flash: the target, its neighbours and the tiles round it light up, then fade (lightning flickers)
	var light := _light(parent, mid + Vector3(0, 0.3, 0), _c(look, "glow"), 7.0 * size, 4.2 * size)
	var peak := light.light_energy
	var flicker := bool(st.get("flicker", false))
	var tl := light.create_tween()
	tl.tween_method(func(t: float):
		var e := peak * pow(1.0 - t, 3.0)
		if flicker:
			e *= 0.35 + 0.65 * float(int(t * 22.0) % 2)
		light.light_energy = e, 0.0, 1.0, 0.7)
	tl.tween_callback(light.queue_free)
	# 2 a hot flash
	var flash := _glow(parent, mid, _c(look, "glow"), 0.5 * size)
	var tf := flash.create_tween().set_parallel()
	tf.tween_property(flash, "scale", Vector3.ONE * 3.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tf.tween_property(flash, "transparency", 1.0, 0.18)
	_free_later(flash, 0.25)
	# 3 the sheet's painted burst
	EffectLibrary.burst(parent, look, mid, size)
	# 4 a column of flowing noise that shoots up and burns away
	_column(parent, look, at, size * float(st.get("column", 1.0)))
	# 5 the shockwave on the ground
	_shockwave(parent, look, at, 1.6 * size, 0.0, 0.5)
	# 6 debris thrown out
	_debris(parent, look, mid, size)
	# 7 smoke, mist or gas
	if st.has("smoke"):
		var sc: Array = st.smoke
		_smoke(parent, at + Vector3(0, 0.4, 0), size, Color(sc[0], sc[1], sc[2], sc[3]))
	# 8 motes lingering
	var lin := _motes(parent, look, 18, 1.5)
	lin.global_position = at + Vector3(0, 0.15, 0)
	lin.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	lin.emission_box_extents = Vector3(0.6, 0.05, 0.6) * size
	lin.direction = Vector3.UP
	lin.spread = 20.0
	lin.initial_velocity_min = 0.3
	lin.initial_velocity_max = 0.8
	lin.gravity = Vector3(0, 0.3, 0)
	lin.scale_amount_min = 0.25
	lin.scale_amount_max = 0.5
	lin.one_shot = false
	lin.emitting = true
	_stop_after(lin, 1.1, 1.6)
	# 9 a mark on the tiles, fading
	if st.has("mark"):
		_mark(parent, look, String(st.mark), at, size)


# ---------- parts ----------

static func _ok(parent: Node3D) -> bool:
	return parent != null and parent.is_inside_tree() and EffectLibrary.live < EffectLibrary.MAX_LIVE


static func _debris_gravity(look: String) -> Vector3:
	match String(_style(look).get("debris", "fall")):
		"fall":
			return Vector3(0, -9.0, 0)
		"rise":
			return Vector3(0, 2.5, 0)
		"bubble":
			return Vector3(0, 1.2, 0)
	return Vector3.ZERO


static func _debris(parent: Node3D, look: String, mid: Vector3, size: float) -> void:
	var kind := String(_style(look).get("debris", "fall"))
	var sp := _motes(parent, look, int(46 * size), 0.9)
	sp.global_position = mid
	sp.explosiveness = 0.95
	sp.scale_amount_min = 0.35
	sp.scale_amount_max = 0.7
	sp.gravity = _debris_gravity(look)
	match kind:
		"fall":  # thrown up and out, falling back
			sp.direction = Vector3.UP
			sp.spread = 75.0
			sp.initial_velocity_min = 2.0 * size
			sp.initial_velocity_max = 4.5 * size
		"burst":  # fast and short, every way
			sp.lifetime = 0.35
			sp.spread = 180.0
			sp.initial_velocity_min = 4.0 * size
			sp.initial_velocity_max = 7.0 * size
			sp.damping_min = 6.0
			sp.damping_max = 10.0
		"rise":  # motes floating up out of the light
			sp.lifetime = 1.3
			sp.explosiveness = 0.5
			sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			sp.emission_sphere_radius = 0.6 * size
			sp.direction = Vector3.UP
			sp.spread = 25.0
			sp.initial_velocity_min = 0.6
			sp.initial_velocity_max = 1.6
		"bubble":  # slow bubbles welling up
			sp.lifetime = 1.4
			sp.explosiveness = 0.3
			sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			sp.emission_box_extents = Vector3(0.6, 0.1, 0.6) * size
			sp.direction = Vector3.UP
			sp.spread = 15.0
			sp.initial_velocity_min = 0.3
			sp.initial_velocity_max = 0.9
			sp.scale_amount_min = 0.6
			sp.scale_amount_max = 1.2
		"swirl":  # whirling round the target
			sp.lifetime = 1.0
			sp.explosiveness = 0.7
			sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
			sp.emission_ring_axis = Vector3.UP
			sp.emission_ring_radius = 0.7 * size
			sp.emission_ring_inner_radius = 0.4 * size
			sp.emission_ring_height = 0.6
			sp.direction = Vector3.UP
			sp.spread = 10.0
			sp.initial_velocity_min = 0.8
			sp.initial_velocity_max = 1.6
			sp.orbit_velocity_min = 1.2
			sp.orbit_velocity_max = 1.8
			sp.tangential_accel_min = 4.0
			sp.tangential_accel_max = 7.0
		"inward":  # flung out, then pulled back into a point
			sp.lifetime = 0.8
			sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
			sp.emission_sphere_radius = 1.3 * size
			sp.initial_velocity_min = 0.0
			sp.initial_velocity_max = 0.0
			sp.radial_accel_min = -14.0
			sp.radial_accel_max = -9.0
	sp.emitting = true
	_free_later(sp, sp.lifetime + 0.3)


static func _light(parent: Node3D, pos: Vector3, col: Color, energy: float, rng: float, local := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	parent.add_child(l)
	if local:
		l.position = pos
	else:
		l.global_position = pos
	return l


## A soft additive billboard glow; scale it with `scale`.
static func _glow(parent: Node3D, pos: Vector3, col: Color, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = EffectLibrary.texture("soft")
	m.albedo_color = col
	m.render_priority = 7
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	return mi


## Additive motes of the look's texture, from its core colour through its colour to a dark edge as they die, shrinking.
static func _motes(parent: Node, look: String, amount: int, life: float) -> CPUParticles3D:
	var l := EffectLibrary.look(look)
	var ps := CPUParticles3D.new()
	ps.amount = clampi(amount, 1, 96)
	ps.lifetime = life
	ps.one_shot = true
	ps.emitting = false
	ps.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.12 * (1.5 if String(l.get("tex", "soft")) != "soft" else 1.0)
	ps.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = EffectLibrary.texture(String(l.get("tex", "soft")))
	m.render_priority = 7
	ps.material_override = m
	var col := _c(look, "color")
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color(_c(look, "core"), 1.0), Color(col, 1.0), Color(col.darkened(0.5), 0.0)])
	ps.color_ramp = g
	var c := Curve.new()
	c.add_point(Vector2(0, 1.0))
	c.add_point(Vector2(1, 0.2))
	ps.scale_amount_curve = c
	ps.scale_amount_min = 0.6
	ps.scale_amount_max = 1.2
	parent.add_child(ps)
	return ps


static func _smoke(parent: Node3D, at: Vector3, size: float, col: Color) -> void:
	var ps := CPUParticles3D.new()
	ps.amount = 14
	ps.lifetime = 1.4
	ps.one_shot = true
	ps.explosiveness = 0.6
	ps.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.7 * size
	ps.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = EffectLibrary.texture("soft")
	m.render_priority = 5
	ps.material_override = m
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	g.colors = PackedColorArray([Color(col, 0.0), col, Color(col.lightened(0.15), 0.0)])
	ps.color_ramp = g
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = 0.35 * size
	ps.direction = Vector3.UP
	ps.spread = 25.0
	ps.initial_velocity_min = 0.5
	ps.initial_velocity_max = 1.1
	ps.gravity = Vector3(0, 0.4, 0)
	ps.damping_min = 0.6
	ps.damping_max = 1.0
	var c := Curve.new()
	c.add_point(Vector2(0, 0.5))
	c.add_point(Vector2(1, 1.6))
	ps.scale_amount_curve = c
	parent.add_child(ps)
	ps.global_position = at
	parent.get_tree().create_timer(0.12).timeout.connect(func(): if is_instance_valid(ps): ps.emitting = true)
	_free_later(ps, 1.8)


## The column: an open cone of noise scrolling along it, additive, that rises and then burns away (the shader's `burn` 0 -> 1).
static func _column(parent: Node3D, look: String, at: Vector3, size: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12 * size
	cm.bottom_radius = 0.55 * size
	cm.height = 1.9 * size
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 24
	cm.rings = 4
	mi.mesh = cm
	var m := _material(look, 0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = at + Vector3(0, cm.height * 0.5, 0)
	mi.scale = Vector3(0.6, 0.15, 0.6)
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "position:y", mi.position.y, 0.16).from(mi.position.y - cm.height * 0.4)
	tw.tween_method(func(v: float): m.set_shader_parameter("burn", v), 0.0, 1.0, 0.55).set_delay(0.08)
	_free_later(mi, 0.7)


## A flat ring lying on the ground that opens to `radius` tiles over `secs` and burns away.
static func _shockwave(parent: Node3D, look: String, at: Vector3, radius: float, delay: float, secs: float) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * 2.0
	mi.mesh = pm
	var m := _material(look, 1)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = at + Vector3(0, EffectLibrary.GROUND + 0.02, 0)
	mi.scale = Vector3.ONE * 0.05
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3(radius, 1.0, radius), secs).set_delay(delay).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): m.set_shader_parameter("burn", v), 0.0, 1.0, secs).set_delay(delay + secs * 0.25)
	_free_later(mi, delay + secs * 1.3)


static func _mark(parent: Node3D, look: String, kind: String, at: Vector3, size: float) -> void:
	var d := Decal.new()
	d.texture_albedo = _mark_tex(kind, look)
	d.size = Vector3(1.9 * size, 0.8, 1.9 * size)
	d.modulate = Color(1, 1, 1, 0.0)
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	if kind == "glow":  # a holy mark shines rather than stains
		d.texture_emission = d.texture_albedo
		d.emission_energy = 1.5
	parent.add_child(d)
	d.global_position = at + Vector3(0, 0.1, 0)
	d.rotation.y = randf() * TAU
	var tw := d.create_tween()
	tw.tween_property(d, "modulate:a", 0.85, 0.15)
	tw.tween_interval(1.6)
	tw.tween_property(d, "modulate:a", 0.0, 1.2)
	tw.tween_callback(d.queue_free)
	EffectLibrary.live += 1
	d.tree_exited.connect(func(): EffectLibrary.live = maxi(EffectLibrary.live - 1, 0))


# ---------- materials and textures ----------

## mode 0: the column (fades to the top); mode 1: the ground ring. Coloured from the look: core (hot), colour (middle), a darkened edge.
static func _material(look: String, mode: int) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("noise", _noise_tex())
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("burn", 0.0)
	m.set_shader_parameter("speed", float(_style(look).get("scroll", 1.6)))
	var col := _c(look, "color")
	m.set_shader_parameter("hot", _c(look, "core"))
	m.set_shader_parameter("mid", col)
	m.set_shader_parameter("edge", col.darkened(0.55))
	m.render_priority = 6
	return m


const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D noise : repeat_enable, filter_linear;
uniform int mode = 0;
uniform float burn = 0.0;
uniform float speed = 1.6;
uniform vec3 hot : source_color = vec3(1.0, 0.8, 0.4);
uniform vec3 mid : source_color = vec3(1.0, 0.45, 0.08);
uniform vec3 edge : source_color = vec3(0.6, 0.08, 0.02);
void fragment() {
	float shape;
	float n;
	if (mode == 0) {
		// UV.x round the cone, UV.y down it: licks moving up, thinning to the tip
		n = texture(noise, vec2(UV.x * 2.0, UV.y * 0.8 + TIME * speed)).r;
		n = n * 0.75 + texture(noise, vec2(UV.x * 4.0 + 0.3, UV.y * 1.6 + TIME * speed * 1.7)).r * 0.35;
		shape = smoothstep(0.0, 0.75, UV.y) * smoothstep(1.0, 0.9, UV.y);
	} else {
		vec2 p = UV - 0.5;
		float d = length(p) * 2.0;
		float a = atan(p.y, p.x) / 6.2832;
		n = texture(noise, vec2(a * 3.0, d * 0.6 - TIME * speed * 0.5)).r;
		shape = smoothstep(0.55, 0.92, d) * smoothstep(1.0, 0.94, d);
	}
	float v = n * shape * 1.6;
	float cut = smoothstep(burn, burn + 0.25, v);
	vec3 c = mix(edge, mid, smoothstep(0.25, 0.6, v));
	c = mix(c, hot, smoothstep(0.75, 1.1, v));
	ALBEDO = c * 1.3 * cut;
	ALPHA = cut;
}
"""


static func _noise_tex() -> Texture2D:
	if _noise == null:
		var nt := NoiseTexture2D.new()
		nt.width = 256
		nt.height = 256
		nt.seamless = true
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_CELLULAR
		fn.frequency = 0.03
		fn.fractal_type = FastNoiseLite.FRACTAL_FBM
		fn.fractal_octaves = 3
		fn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		nt.noise = fn
		nt.normalize = true
		_noise = nt
	return _noise


## A blotch for the tiles, ragged at the edge: scorch (dark with a hot middle), frost (pale), wet (dark blue), puddle (green), dark (purple-black),
## glow (gold, shown as light), scorch_faint (a light burn).
static func _mark_tex(kind: String, look: String) -> Texture2D:
	if _marks.has(kind):
		return _marks[kind]
	var base: Color
	var inner: Color
	var strength := 0.9
	match kind:
		"scorch":
			base = Color(0.06, 0.04, 0.03)
			inner = Color(0.56, 0.16, 0.03)
		"scorch_faint":
			base = Color(0.1, 0.08, 0.06)
			inner = Color(0.5, 0.45, 0.2)
			strength = 0.5
		"frost":
			base = Color(0.78, 0.9, 1.0)
			inner = Color(0.95, 0.98, 1.0)
			strength = 0.7
		"wet":
			base = Color(0.05, 0.1, 0.2)
			inner = Color(0.1, 0.2, 0.35)
			strength = 0.55
		"puddle":
			base = Color(0.22, 0.35, 0.05)
			inner = Color(0.5, 0.75, 0.1)
			strength = 0.7
		"dark":
			base = Color(0.08, 0.02, 0.12)
			inner = Color(0.35, 0.1, 0.5)
		_:  # glow
			base = _c(look, "color")
			inner = _c(look, "core")
			strength = 0.6
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var fn := FastNoiseLite.new()
	fn.frequency = 0.06
	fn.seed = 7
	for y in n:
		for x in n:
			var u := (float(x) + 0.5) / n * 2.0 - 1.0
			var v := (float(y) + 0.5) / n * 2.0 - 1.0
			var d := sqrt(u * u + v * v) + fn.get_noise_2d(x, y) * 0.35
			var a := clampf((0.95 - d) * 2.5, 0.0, 1.0)
			var k := clampf((0.45 - d) * 3.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(base.lerp(inner, k), a * strength))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_marks[kind] = t
	return t


# ---------- housekeeping ----------

static func _stop_after(ps: CPUParticles3D, secs: float, tail: float) -> void:
	ps.get_tree().create_timer(secs).timeout.connect(func(): if is_instance_valid(ps): ps.emitting = false)
	_free_later(ps, secs + tail + 0.1)


static func _free_later(n: Node, secs: float) -> void:
	EffectLibrary.live += 1
	n.get_tree().create_timer(secs).timeout.connect(func():
		EffectLibrary.live = maxi(EffectLibrary.live - 1, 0)
		if is_instance_valid(n):
			n.queue_free())
