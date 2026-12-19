class_name GridPathfinder
extends RefCounted
## Wraps Godot's AStar3D for 3D grid pathfinding and Dijkstra-based movement range queries.

var allow_diagonals: bool = false
var max_step_up: int = 1
var max_step_down: int = 2
var allow_vertical_stack: bool = true

var _astar := AStar3D.new()
var _grid_data: GridData
var _coord_to_id: Dictionary = {}
var _id_to_coord: Dictionary = {}


func build(grid_data: GridData) -> void:
	_grid_data = grid_data
	_astar.clear()
	_coord_to_id.clear()
	_id_to_coord.clear()

	if _grid_data == null:
		return

	var next_id := 0
	for tile in _grid_data.get_all_tiles():
		if not _grid_data.is_standable(tile.coord):
			continue
		_astar.add_point(next_id, _grid_data.grid_to_world(tile.coord), tile.move_cost)
		_coord_to_id[tile.coord] = next_id
		_id_to_coord[next_id] = tile.coord
		next_id += 1

	for coord in _coord_to_id.keys():
		var from_id: int = _coord_to_id[coord]
		var neighbors := _grid_data.get_neighbors(
			coord,
			allow_diagonals,
			max_step_up,
			max_step_down,
			allow_vertical_stack
		)
		for n_coord in neighbors:
			if _coord_to_id.has(n_coord):
				var to_id: int = _coord_to_id[n_coord]
				if not _astar.are_points_connected(from_id, to_id, false):
					_astar.connect_points(from_id, to_id, false)


## Updates AStar disabled states to match current tile occupants.
func sync_occupancy(exclude_coord: Variant = null) -> void:
	for coord in _coord_to_id.keys():
		var id: int = _coord_to_id[coord]
		var tile := _grid_data.get_tile(coord)
		var blocked: bool = tile != null and tile.is_occupied() and coord != exclude_coord
		_astar.set_point_disabled(id, blocked)


func find_path(from: Vector3i, to: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = []
	if not _coord_to_id.has(from) or not _coord_to_id.has(to):
		return path

	var id_path := _astar.get_id_path(_coord_to_id[from], _coord_to_id[to])
	for id in id_path:
		path.append(_id_to_coord[id])
	return path


## Returns all reachable coordinates from `origin` within `max_cost` mapped to their Dijkstra cost.
func get_reachable_costs(
	origin: Vector3i,
	max_cost: float,
	ignore_occupants: bool = false
) -> Dictionary:
	if _grid_data == null or not _coord_to_id.has(origin):
		return {}

	var costs: Dictionary = {origin: 0.0}
	var frontier: Array[Vector3i] = [origin]

	while not frontier.is_empty():
		# Pop lowest-cost node
		var best_idx := 0
		var best_cost: float = costs[frontier[0]]
		for i in range(1, frontier.size()):
			var c: float = costs[frontier[i]]
			if c < best_cost:
				best_cost = c
				best_idx = i

		var current: Vector3i = frontier[best_idx]
		frontier.remove_at(best_idx)

		var neighbors := _grid_data.get_neighbors(
			current,
			allow_diagonals,
			max_step_up,
			max_step_down,
			allow_vertical_stack
		)
		for n_coord in neighbors:
			var tile := _grid_data.get_tile(n_coord)
			if tile == null or not _grid_data.is_standable(n_coord):
				continue
			if not ignore_occupants and tile.is_occupied():
				continue

			var step_cost := tile.move_cost
			if n_coord.x != current.x and n_coord.z != current.z:
				step_cost *= 1.4142
			var new_cost := best_cost + step_cost
			if new_cost <= max_cost and (not costs.has(n_coord) or new_cost < costs[n_coord]):
				costs[n_coord] = new_cost
				if not frontier.has(n_coord):
					frontier.append(n_coord)

	return costs


## Returns all reachable coordinates from `origin` within `max_cost` using Dijkstra.
func get_reachable_tiles(
	origin: Vector3i,
	max_cost: float,
	ignore_occupants: bool = false
) -> Array[Vector3i]:
	var costs := get_reachable_costs(origin, max_cost, ignore_occupants)
	var result: Array[Vector3i] = []
	for coord: Vector3i in costs.keys():
		if coord != origin:
			result.append(coord)
	return result
