class_name MenuSounds
extends Node
## The menus' sounds outside the battle HUD (owner, Dec 2026: "the same vibe as Final Fantasy cursor sounds"; the sounds themselves are
## ui_* in tools/audio/forge_sfx.py). `MenuSounds.wire(root)` puts one of these under a menu; it gives every button, list and tab bar
## inside it (now and added later) its sounds:
##   cursor    the selection moves: a key or the stick moves the focus, the mouse comes over a button, a list or tab row changes (ui_hover)
##   confirm   a button is pressed, a list row is activated (ui_confirm; a toggle clicks, ui_click)
##   back      a menu closes or steps back: the menus call `MenuSounds.back(self)` where they handle ui_cancel (ui_back)
## The battle HUD wires its own buttons (BattleHud._wire_buttons): anything already marked "ui_sound" is left alone. Sounds play on the
## scene tree's root, so a press that changes the screen is still heard. Nothing here changes what a menu does.

const META := "ui_sound"
const QUIET_MS := 160  ## no cursor sound this soon after a menu opens or a press (the focus a screen grabs by itself is not a move)

static var _quiet_until := 0

var _root: Node


## Wires `root` and everything put under it later. Returns the watcher (a child of `root`).
static func wire(root: Node) -> MenuSounds:
	var w := MenuSounds.new()
	w.name = "MenuSounds"
	w._root = root
	root.add_child(w)
	return w


## Plays a sound for the menus (on the root, so it outlives the screen). Returns whether it is sounding.
static func play(host: Node, event: String) -> bool:
	if host == null or not host.is_inside_tree():
		return false
	if event != "ui_hover":
		hush()
	return CombatAudio.play(host.get_tree().root, event)


## A menu closed or stepped back.
static func back(host: Node) -> bool:
	return play(host, "ui_back")


## A press the player could not make (nothing to confirm, a locked choice).
static func error(host: Node) -> bool:
	return play(host, "ui_error")


static func hush(ms := QUIET_MS) -> void:
	_quiet_until = Time.get_ticks_msec() + ms


func _ready() -> void:
	hush()
	_wire_all(_root)
	get_tree().node_added.connect(_on_added)


func _exit_tree() -> void:
	if get_tree() != null and get_tree().node_added.is_connected(_on_added):
		get_tree().node_added.disconnect(_on_added)


func _on_added(n: Node) -> void:
	if _root != null and is_instance_valid(_root) and _root.is_ancestor_of(n):
		_wire_one.call_deferred(n)  # after the frame's own wiring (the battle HUD marks its buttons first)


func _wire_all(n: Node) -> void:
	_wire_one(n)
	for c in n.get_children():
		_wire_all(c)


func _wire_one(n: Node) -> void:
	if n == null or not is_instance_valid(n) or n.has_meta(META):
		return
	if n is BaseButton:
		n.set_meta(META, true)
		var b := n as BaseButton
		b.mouse_entered.connect(func():
			if not b.disabled and b.is_visible_in_tree():
				_cursor(b))
		b.focus_entered.connect(func():
			if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not b.is_hovered():
				_cursor(b))
		b.pressed.connect(func(): play(b, "ui_click" if b.toggle_mode else "ui_confirm"))
	elif n is ItemList:
		n.set_meta(META, true)
		var l := n as ItemList
		l.item_selected.connect(func(_i: int): _cursor(l))
		l.item_activated.connect(func(_i: int): play(l, "ui_confirm"))
	elif n is TabBar:
		n.set_meta(META, true)
		var t := n as TabBar
		t.tab_changed.connect(func(_i: int): _cursor(t))


func _cursor(c: Node) -> void:
	if Time.get_ticks_msec() < _quiet_until or not c.is_inside_tree():
		return
	CombatAudio.play(c.get_tree().root, "ui_hover")
