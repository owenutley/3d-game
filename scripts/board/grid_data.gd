class_name GridData
extends RefCounted
## Stores 3D grid cells keyed by Vector3i and handles coordinate math and neighbor queries.

const CARDINAL_OFFSETS: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
]

const DIAGONAL_OFFSETS: Array[Vector2i] = [
	Vector2i(1, 1),
	Vector2i(1, -1),
	Vector2i(-1, 1),
	Vector2i(-1, -1),
]

var grid_size: Vector3i = Vector3i(12, 3, 12)
var cell_size: Vector3 = Vector3(2.0, 2.0, 2.0)
var origin_offset: Vector3 = Vector3.ZERO

# Maps Vector3i -> GridTileData
var _tiles: Dictionary = {}


func _init(
	p_grid_size: Vector3i = Vector3i(12, 3, 12),
	p_cell_size: Vector3 = Vector3(2.0, 2.0, 2.0),
	center_horizontally: bool = true
) -> void:
	grid_size = p_grid_size
	cell_size = p_cell_size
	if center_horizontally:
		origin_offset = Vector3(
			-(grid_size.x - 1) * cell_size.x * 0.5,
			0.0,
			-(grid_size.z - 1) * cell_size.z * 0.5
		)


func is_in_bounds(coord: Vector3i) -> bool:
	return (
		coord.x >= 0 and coord.x < grid_size.x
		and coord.y >= 0 and coord.y < grid_size.y
		and coord.z >= 0 and coord.z < grid_size.z
	)


func set_tile(tile: GridTileData) -> void:
	if not is_in_bounds(tile.coord):
		push_warning("GridData.set_tile: coord %s out of bounds %s" % [tile.coord, grid_size])
		return
	_tiles[tile.coord] = tile


func get_tile(coord: Vector3i) -> GridTileData:
	return _tiles.get(coord, null)


func remove_tile(coord: Vector3i) -> void:
	_tiles.erase(coord)


func has_tile(coord: Vector3i) -> bool:
	return _tiles.has(coord)


## Returns true if a unit can stand on `coord` (walkable and not buried directly under another block).
func is_standable(coord: Vector3i) -> bool:
	var tile := get_tile(coord)
	if tile == null or not tile.walkable:
		return false
	return not has_tile(coord + Vector3i.UP)


## Returns true if stepping from `from_coord` to `to_coord` is clear of blocking ceiling/bridge tiles.
func has_clear_step(from_coord: Vector3i, to_coord: Vector3i) -> bool:
	if not is_standable(to_coord):
		return false
	if to_coord.y < from_coord.y:
		for y in range(to_coord.y + 1, from_coord.y + 1):
			if has_tile(Vector3i(to_coord.x, y, to_coord.z)):
				return false
	elif to_coord.y > from_coord.y:
		for y in range(from_coord.y + 1, to_coord.y + 1):
			if has_tile(Vector3i(from_coord.x, y, from_coord.z)):
				return false
	return true


func get_all_tiles() -> Array[GridTileData]:
	var result: Array[GridTileData] = []
	for tile in _tiles.values():
		result.append(tile)
	return result


func get_all_coords() -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for coord in _tiles.keys():
		result.append(coord)
	return result


func clear() -> void:
	_tiles.clear()


static func create_default_tile(coord: Vector3i, terrain: GridTileData.TerrainType) -> GridTileData:
	var walkable := terrain != GridTileData.TerrainType.OBSTACLE
	var cost := 1.0
	match terrain:
		GridTileData.TerrainType.WATER:
			cost = 2.0
		GridTileData.TerrainType.HAZARD:
			cost = 1.5
	return GridTileData.new(coord, terrain, walkable, cost)


func to_dict() -> Dictionary:
	var tiles_sorted := get_all_tiles()
	tiles_sorted.sort_custom(func(a: GridTileData, b: GridTileData) -> bool:
		if a.coord.y != b.coord.y:
			return a.coord.y < b.coord.y
		if a.coord.z != b.coord.z:
			return a.coord.z < b.coord.z
		return a.coord.x < b.coord.x
	)

	var terrain_names := GridTileData.TerrainType.keys()
	var tiles_arr: Array[Dictionary] = []
	for tile: GridTileData in tiles_sorted:
		var terrain_value: Variant = (
			terrain_names[tile.terrain_type]
			if tile.terrain_type >= 0 and tile.terrain_type < terrain_names.size()
			else tile.terrain_type
		)
		tiles_arr.append({
			"x": tile.coord.x,
			"y": tile.coord.y,
			"z": tile.coord.z,
			"terrain": terrain_value,
			"walkable": tile.walkable,
			"move_cost": tile.move_cost,
		})
	return {
		"grid_size": [grid_size.x, grid_size.y, grid_size.z],
		"cell_size": [cell_size.x, cell_size.y, cell_size.z],
		"tiles": tiles_arr,
	}


static func _parse_terrain(raw: Variant) -> GridTileData.TerrainType:
	if raw is String:
		var key := (raw as String).strip_edges().to_upper()
		if GridTileData.TerrainType.has(key):
			return GridTileData.TerrainType[key] as GridTileData.TerrainType
	elif raw is int or raw is float:
		var idx := int(raw)
		if idx >= 0 and idx < GridTileData.TerrainType.size():
			return idx as GridTileData.TerrainType
	return GridTileData.TerrainType.GROUND


static func from_dict(data: Dictionary) -> GridData:
	var gs: Array = data.get("grid_size", [12, 4, 12])
	var cs: Array = data.get("cell_size", [2.0, 2.0, 2.0])
	var grid := GridData.new(
		Vector3i(int(gs[0]), int(gs[1]), int(gs[2])),
		Vector3(float(cs[0]), float(cs[1]), float(cs[2])),
		true
	)
	var tiles_arr: Array = data.get("tiles", [])
	for entry_var in tiles_arr:
		if entry_var is Dictionary:
			var entry: Dictionary = entry_var
			var coord := Vector3i(int(entry["x"]), int(entry["y"]), int(entry["z"]))
			var terrain := _parse_terrain(entry.get("terrain", GridTileData.TerrainType.GROUND))
			var walkable := bool(entry.get("walkable", true))
			var cost := float(entry.get("move_cost", 1.0))
			if grid.is_in_bounds(coord):
				grid.set_tile(GridTileData.new(coord, terrain, walkable, cost))
	return grid


## Returns the world-space center of the tile cell at `coord`.
func grid_to_world(coord: Vector3i) -> Vector3:
	return origin_offset + Vector3(
		coord.x * cell_size.x,
		coord.y * cell_size.y,
		coord.z * cell_size.z
	)


## Returns the top-surface world position where a unit/highlight sits on `coord`.
func grid_to_surface_world(coord: Vector3i) -> Vector3:
	return grid_to_world(coord) + Vector3(0.0, cell_size.y * 0.5, 0.0)


## Converts a world-space position back into the nearest grid Vector3i.
func world_to_grid(world_pos: Vector3) -> Vector3i:
	var local := world_pos - origin_offset
	return Vector3i(
		roundi(local.x / cell_size.x),
		roundi(local.y / cell_size.y),
		roundi(local.z / cell_size.z)
	)


## Returns walkable neighbor coordinates reachable from `coord` within step limits.
func get_neighbors(
	coord: Vector3i,
	allow_diagonals: bool = false,
	max_step_up: int = 1,
	max_step_down: int = 2,
	allow_vertical_stack: bool = true
) -> Array[Vector3i]:
	var neighbors: Array[Vector3i] = []
	var offsets: Array[Vector2i] = CARDINAL_OFFSETS.duplicate()
	if allow_diagonals:
		offsets.append_array(DIAGONAL_OFFSETS)

	for offset: Vector2i in offsets:
		var nx: int = coord.x + offset.x
		var nz: int = coord.z + offset.y
		for dy in range(-max_step_down, max_step_up + 1):
			var candidate := Vector3i(nx, coord.y + dy, nz)
			if has_clear_step(coord, candidate):
				neighbors.append(candidate)

	if allow_vertical_stack:
		for dy in [-1, 1]:
			var vertical := Vector3i(coord.x, coord.y + dy, coord.z)
			if is_standable(vertical):
				neighbors.append(vertical)

	return neighbors
