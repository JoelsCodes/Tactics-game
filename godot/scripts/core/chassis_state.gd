class_name ChassisState
extends Resource
## One character's chassis progress (the chassis system, Dec 2026; see Chassis): the chassis worn now, the chassis points (CP) earned in each
## chassis, and the three passives equipped. Passives and chassis levels are never stored: they follow from the points (Chassis.level_of).

@export var id: StringName = &"squire"  ## the chassis worn now
@export var points := {}  ## chassis id (String) -> CP earned in it, all time
@export var equipped := {"reaction": "", "support": "", "movement": ""}  ## slot -> passive id ("" = empty)


func cp(chassis: StringName) -> int:
	return int(points.get(String(chassis), 0))


func add_cp(chassis: StringName, n: int) -> void:
	if n > 0:
		points[String(chassis)] = cp(chassis) + n
		emit_changed()
