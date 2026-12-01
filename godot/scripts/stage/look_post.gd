class_name LookPost
extends CanvasLayer
## Whole-frame look over the 3D picture and under the HUD (shaders/look_post.gdshader): tilt-shift blur, split-tone grade, bloom, vignette.
## Since the Dec 2026 HD-2D pass it is on in battles and the base at High graphics, at the gentle settings of `hd2d()`: a soft tilt-shift at the
## top and bottom, a little bloom, cool shadows against warm lights and a soft vignette. Lower graphics, or the pause menu's Graphics setting,
## turns it off. (The test scenes still add the stronger prototype for `look=ref`.)

var material := ShaderMaterial.new()


func _init() -> void:
	layer = -1
	name = "LookPost"
	material.shader = load("res://shaders/look_post.gdshader")
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.material = material
	add_child(r)


const HD2D := {"blur_px": 3.2, "focus_center": 0.5, "focus_half": 0.3, "contrast": 1.03, "saturation": 1.05,
	"shadow_tint": Color(0.93, 0.97, 1.05), "light_tint": Color(1.04, 1.01, 0.95), "bloom": 0.12, "vignette": 0.22, "exposure": 1.02}


## The game's own gentle version of the look.
static func hd2d() -> LookPost:
	var look := LookPost.new()
	for k in HD2D:
		look.material.set_shader_parameter(k, HD2D[k])
	look.name = "HD2DLook"
	return look


## Adds the look to `host` (or shows / hides the one it has) for the graphics quality in force.
static func apply_to(host: Node) -> void:
	var look := host.get_node_or_null("HD2DLook") as LookPost
	var want := Board3D.quality >= Board3D.Quality.HIGH
	if look == null and want:
		look = hd2d()
		host.add_child(look)
	if look != null:
		look.visible = want

