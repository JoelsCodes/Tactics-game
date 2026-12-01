class_name WorldMapArt
extends Control
## The world map's picture (owner, Dec 2026: "a unique beautiful art style that fits our game but looks premium and not like a game"): one
## painted atlas page, gouache and ink on warm paper, of the cliff garden (the base), the walled city of Hollowmark, the glass-vaulted station
## and its railway, the old arena and the canal wharf below the quarry hills, made with OpenAI's image model through Codex
## (codex/hollowmark-world-map: gen_image.py, prompt_v1.txt). It is drawn to cover the screen, kept clear of the place panel on the right.
##
## Over it, in the same atlas manner: routes as inked dotted paths between neighbours (warm gold where both ends are open), places the story
## has not reached under a pale paper mist, each place's name on a small cartouche, and the party's own marker, a wax-seal token that travels
## the routes to the place picked (`travel_to`, through the places between). Reports which place is at a point (`pick`).

const PICTURE := "res://assets/ui/world_map.png"
const PANEL := 600.0  ## the right part of the screen the place panel takes
const FOCUS := Vector2(0.06, 0.86)  ## the part of the picture's width that holds every place: kept in the open part of the screen
const SPEED := 900.0  ## how fast the token walks, in screen pixels a second (a trip takes TRIP_MIN to TRIP_MAX seconds)
const TRIP_MIN := 0.45
const TRIP_MAX := 1.3
const INK := Color(0.16, 0.11, 0.07)
const GOLD := Color(0.93, 0.77, 0.38)
const PAPER := Color(0.96, 0.92, 0.82)

var places: Array = WorldData.PLACES
var unlocked: Callable = func(_id): return true  ## StringName -> bool
var selected: StringName = &""
var token_place: StringName = &""  ## where the party's marker stands (or is going)
var picture: Texture2D
var _t := 0.0
var _trip: Array[Vector2] = []  ## the token's road, screen points, while it travels
var _trip_len := 0.0
var _trip_done := 0.0
var _trip_secs := 1.0
var _trip_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(PICTURE):
		picture = load(PICTURE)


func _process(delta: float) -> void:
	_t += delta
	if traveling():
		_trip_t = minf(_trip_secs, _trip_t + delta)
		var k := _trip_t / _trip_secs
		_trip_done = _trip_len * (k * k * (3.0 - 2.0 * k))  # eases out of the start and into the stop
		if _trip_t >= _trip_secs:
			_trip.clear()
	queue_redraw()


# ---------- where things are ----------

## The picture's scale and top-left on the screen: it covers the whole screen, and the places' band (FOCUS) sits in the open part.
func layout() -> Array:  # [scale, origin]
	var iw := 1536.0
	var ih := 1024.0
	if picture != null:
		iw = picture.get_width()
		ih = picture.get_height()
	var open_w := maxf(1.0, size.x - PANEL)
	var s := maxf(size.x / iw, size.y / ih)
	s = maxf(s, open_w / ((FOCUS.y - FOCUS.x) * iw))  # a narrow screen: zoom so the band still fits
	var band := (FOCUS.y - FOCUS.x) * iw * s
	var x := (open_w - band) * 0.5 - FOCUS.x * iw * s
	x = clampf(x, size.x - iw * s, 0.0)
	var y := (size.y - ih * s) * 0.5
	return [s, Vector2(x, y)]


## `pos` in WorldData is a fraction of the picture (where the place is painted).
func center_of(p: Dictionary) -> Vector2:
	var l := layout()
	var iw := float(picture.get_width()) if picture != null else 1536.0
	var ih := float(picture.get_height()) if picture != null else 1024.0
	return l[1] + Vector2(p.pos.x * iw, p.pos.y * ih) * float(l[0])


func radius_of(p: Dictionary) -> float:
	var k: float = {"base": 0.06, "keep": 0.075}.get(p.kind, 0.07)
	return k * size.y


## The place under `at` (local position), or &"".
func pick(at: Vector2) -> StringName:
	var best: StringName = &""
	var best_d := INF
	for p in places:
		var d := at.distance_to(center_of(p))
		if d <= radius_of(p) * 1.25 and d < best_d:
			best = p.id
			best_d = d
	return best


# ---------- the party's marker ----------

func traveling() -> bool:
	return not _trip.is_empty()


## Where the marker is drawn now.
func token_point() -> Vector2:
	if traveling():
		return _along(_trip, _trip_done)
	var p := WorldData.place(token_place)
	return center_of(p) if not p.is_empty() else Vector2(-100, -100)


## Puts the marker at `id` at once (the screen opening).
func place_token(id: StringName) -> void:
	token_place = id
	_trip.clear()


## Sends the marker to `id` along the routes, through the places between (only open ones). Returns the places walked through, the
## start and the end included (empty when there is no open road, or it is there already).
func travel_to(id: StringName) -> Array[StringName]:
	var path := route(token_place, id)
	if path.size() < 2:
		if token_place == &"":
			place_token(id)
		return path
	var from := token_point()
	var pts: Array[Vector2] = [from]
	for i in range(1, path.size()):
		var a := center_of(WorldData.place(path[i - 1])) if i > 1 else from
		var seg := _curve(a, center_of(WorldData.place(path[i])))
		pts.append_array(seg.slice(1))
	_trip = pts
	_trip_len = _length(pts)
	_trip_done = 0.0
	_trip_t = 0.0
	_trip_secs = clampf(_trip_len / SPEED, TRIP_MIN, TRIP_MAX)
	token_place = id
	return path


## The shortest road from `a` to `b` over the routes, through open places only (a breadth-first search). Empty when there is none.
func route(a: StringName, b: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if a == &"" or b == &"" or not unlocked.call(b):
		return out
	if a == b:
		out.append(a)
		return out
	var came := {a: a}
	var queue: Array[StringName] = [a]
	while not queue.is_empty():
		var at: StringName = queue.pop_front()
		if at == b:
			break
		for n in WorldData.place(at).get("links", []):
			if not came.has(n) and unlocked.call(n):
				came[n] = at
				queue.append(n)
	if not came.has(b):
		return out
	var at2: StringName = b
	while at2 != a:
		out.push_front(at2)
		at2 = came[at2]
	out.push_front(a)
	return out


# ---------- drawing ----------

func _draw() -> void:
	var l := layout()
	if picture != null:
		draw_texture_rect(picture, Rect2(l[1], Vector2(picture.get_width(), picture.get_height()) * float(l[0])), false)
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#cbbf9f"))
	_shade()
	_routes()
	for p in places:
		if not unlocked.call(p.id):
			_mist(p)
	for p in places:
		_place(p)
	_token()


## A soft paper vignette, so the picture reads as a page.
func _shade() -> void:
	var edge := Color(0.12, 0.08, 0.05, 0.42)
	var none := Color(0.12, 0.08, 0.05, 0.0)
	var m := minf(size.x, size.y) * 0.16
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, m), Vector2(0, m)]), PackedColorArray([edge, edge, none, none]))
	draw_polygon(PackedVector2Array([Vector2(0, size.y - m), Vector2(size.x, size.y - m), size, Vector2(0, size.y)]), PackedColorArray([none, none, edge, edge]))
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(m, 0), Vector2(m, size.y), Vector2(0, size.y)]), PackedColorArray([edge, none, none, edge]))


func _routes() -> void:
	var done := {}
	for p in places:
		for other_id in p.links:
			var key := "%s>%s" % [p.id, other_id] if String(p.id) < String(other_id) else "%s>%s" % [other_id, p.id]
			if done.has(key):
				continue
			done[key] = true
			var q := WorldData.place(other_id)
			if q.is_empty():
				continue
			var lit: bool = unlocked.call(p.id) and unlocked.call(other_id)
			_dotted(_curve(center_of(p), center_of(q)), lit)


## A gentle arc between two points, as in a hand-drawn route.
func _curve(a: Vector2, b: Vector2) -> Array[Vector2]:
	var mid := (a + b) * 0.5
	var bend := (b - a).orthogonal().normalized() * (b - a).length() * 0.10
	var pts: Array[Vector2] = []
	for i in 41:
		var t := i / 40.0
		pts.append(a.lerp(mid + bend, t).lerp((mid + bend).lerp(b, t), t))
	return pts


func _length(pts: Array[Vector2]) -> float:
	var n := 0.0
	for i in range(1, pts.size()):
		n += pts[i - 1].distance_to(pts[i])
	return n


func _along(pts: Array[Vector2], d: float) -> Vector2:
	for i in range(1, pts.size()):
		var seg := pts[i - 1].distance_to(pts[i])
		if d <= seg:
			return pts[i - 1].lerp(pts[i], d / maxf(seg, 0.001))
		d -= seg
	return pts[-1]


## Inked dots along a route: a pale halo under each so they read on the painting; warm gold when the road is open.
func _dotted(pts: Array[Vector2], lit: bool) -> void:
	var total := _length(pts)
	var step := 15.0
	var d := step * 0.5
	while d < total:
		var c := _along(pts, d)
		if lit:
			draw_circle(c, 4.6, Color(PAPER, 0.75))
			draw_circle(c, 3.0, GOLD.darkened(0.15))
		else:
			draw_circle(c, 3.4, Color(PAPER, 0.35))
			draw_circle(c, 2.0, Color(INK, 0.45))
		d += step


## A place the story has not reached: a pale paper mist drifting over it.
func _mist(p: Dictionary) -> void:
	var c := center_of(p)
	var r := radius_of(p)
	var s := String(p.id).hash() % 983
	for i in 11:
		var a := Terrain.hash01(s, i, 81) * TAU
		var d := Terrain.hash01(s, i, 82) * r * 0.9
		var drift := Vector2(sin(_t * 0.2 + i), cos(_t * 0.17 + i * 1.3)) * 6.0
		var fp := c + Vector2(cos(a) * 1.3, sin(a) * 0.8) * d + drift
		draw_circle(fp, r * (0.42 + 0.22 * Terrain.hash01(s, i, 83)), Color(PAPER, 0.24))
	draw_circle(c, r * 0.75, Color(PAPER, 0.3))


## The place's pin and its name on a small cartouche under it.
func _place(p: Dictionary) -> void:
	var open: bool = unlocked.call(p.id)
	var c := center_of(p)
	var f: Font = HudStyle.font(true, true)
	var text: String = p.name if open else "Not yet reached"
	var fs := 22
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 30.0
	var above := c.x > size.x - PANEL - 40.0  # a place painted over the panel's column (the wharf, high on the right): its name goes above the pin
	var box := Rect2(c + Vector2(-w * 0.5, -100 if above else 26), Vector2(w, 34))
	draw_rect(Rect2(box.position + Vector2(2, 3), box.size), Color(0, 0, 0, 0.25))
	draw_rect(box, Color(PAPER, 0.93 if open else 0.6))
	draw_rect(box.grow(-3), Color(INK, 0.55 if open else 0.25), false, 1.0)
	draw_string(f, box.position + Vector2(15, 24), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, INK if open else Color(INK, 0.55))
	if not open:
		draw_string(f, c + Vector2(-12, 12), "?", HORIZONTAL_ALIGNMENT_CENTER, 24, 40, Color(INK, 0.7))
		return
	# a small inked pin: a ring with a diamond
	draw_circle(c, 11.0, Color(PAPER, 0.9))
	draw_arc(c, 11.0, 0.0, TAU, 28, INK, 2.0, true)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(6, 0), c + Vector2(0, 6), c + Vector2(-6, 0)]), GOLD.darkened(0.2))
	if p.id == selected:
		var pulse := 0.5 + 0.5 * sin(_t * 3.0)
		draw_arc(c, 19.0 + 5.0 * pulse, 0.0, TAU, 40, Color(GOLD, 0.95 - 0.4 * pulse), 3.0, true)
		draw_arc(c, 32.0 + 8.0 * pulse, 0.0, TAU, 48, Color(GOLD, 0.45 - 0.25 * pulse), 2.0, true)


## The party: a deep red wax seal with a gold rim, riding a little above the pin, bobbing as it walks.
func _token() -> void:
	if token_place == &"":
		return
	var bob := sin(_t * (14.0 if traveling() else 2.2)) * (3.0 if traveling() else 1.5)
	var c := token_point() + Vector2(0, -30 + bob)
	draw_circle(c + Vector2(2, 34 - bob), 9.0, Color(0, 0, 0, 0.25))  # its shadow on the map
	draw_line(c + Vector2(0, 12), c + Vector2(0, 30 - bob), Color(INK, 0.8), 2.0, true)
	draw_circle(c, 15.0, Color(0.48, 0.08, 0.08))
	draw_circle(c + Vector2(-3, -3), 10.0, Color(0.66, 0.14, 0.12))
	draw_arc(c, 15.0, 0.0, TAU, 32, GOLD, 2.5, true)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -7), c + Vector2(5, 3), c + Vector2(-5, 3)]), GOLD)  # the crown's point
