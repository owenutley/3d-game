class_name GridTileData
extends RefCounted
## Pure data representation of a single cell in the 3D battle grid.

enum TerrainType {
	GROUND,
	ELEVATED,
	OBSTACLE,
	WATER,
	HAZARD,
}

var coord: Vector3i
var terrain_type: TerrainType = TerrainType.GROUND
var walkable: bool = true
var move_cost: float = 1.0
var occupant: Node3D = null


func _init(
	p_coord: Vector3i = Vector3i.ZERO,
	p_terrain_type: TerrainType = TerrainType.GROUND,
	p_walkable: bool = true,
	p_move_cost: float = 1.0
) -> void:
	coord = p_coord
	terrain_type = p_terrain_type
	walkable = p_walkable
	move_cost = p_move_cost


func is_occupied() -> bool:
	return occupant != null and is_instance_valid(occupant)


func is_passable() -> bool:
	return walkable and not is_occupied()
