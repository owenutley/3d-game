class_name GridBoard
extends Node3D
## High-level 3D battle grid coordinator combining data, rendering, picking, and pathfinding.

signal tile_hovered(coord: Vector3i, tile: GridTileData)
signal tile_hover_exited
signal tile_clicked(coord: Vector3i, button_index: int, tile: GridTileData)
signal tile_face_clicked(coord: Vector3i, face_normal: Vector3i, button_index: int)
signal empty_ground_clicked(coord: Vector3i, button_index: int)
signal board_changed

const DEFAULT_STAGE_PATH := "res://stages/default_stage.json"

@export var grid_size: Vector3i = Vector3i(12, 4, 12)
@export var cell_size: Vector3 = Vector3(2.0, 2.0, 2.0)
@export var allow_diagonals: bool = false
@export var max_step_up: int = 1
@export var max_step_down: int = 2
@export var allow_vertical_stack: bool = true
@export var generate_demo_board: bool = true

var grid_data: GridData
var renderer: GridRenderer
var picker: GridPicker
var pathfinder: GridPathfinder


func _ready() -> void:
	_setup_children()
	if generate_demo_board:
		if ResourceLoader.exists(DEFAULT_STAGE_PATH) or FileAccess.file_exists(DEFAULT_STAGE_PATH):
			if load_from_file(DEFAULT_STAGE_PATH) != OK:
				build_demo_board()
		else:
			build_demo_board()


func _setup_children() -> void:
	renderer = get_node_or_null("GridRenderer") as GridRenderer
	if renderer == null:
		renderer = GridRenderer.new()
		renderer.name = "GridRenderer"
		add_child(renderer)

	picker = get_node_or_null("GridPicker") as GridPicker
	if picker == null:
		picker = GridPicker.new()
		picker.name = "GridPicker"
		add_child(picker)

	picker.grid_renderer = renderer
	if not picker.tile_hovered.is_connected(_on_picker_tile_hovered):
		picker.tile_hovered.connect(_on_picker_tile_hovered)
	if not picker.tile_hover_exited.is_connected(_on_picker_tile_hover_exited):
		picker.tile_hover_exited.connect(_on_picker_tile_hover_exited)
	if not picker.tile_clicked.is_connected(_on_picker_tile_clicked):
		picker.tile_clicked.connect(_on_picker_tile_clicked)
	if not picker.tile_face_clicked.is_connected(_on_picker_tile_face_clicked):
		picker.tile_face_clicked.connect(_on_picker_tile_face_clicked)
	if not picker.empty_ground_clicked.is_connected(_on_picker_empty_ground_clicked):
		picker.empty_ground_clicked.connect(_on_picker_empty_ground_clicked)

	pathfinder = GridPathfinder.new()
	_sync_pathfinder_settings()


func _sync_pathfinder_settings() -> void:
	if pathfinder == null:
		return
	pathfinder.allow_diagonals = allow_diagonals
	pathfinder.max_step_up = max_step_up
	pathfinder.max_step_down = max_step_down
	pathfinder.allow_vertical_stack = allow_vertical_stack


## Initializes the board with a pre-populated GridData instance.
func initialize_from_data(data: GridData) -> void:
	grid_data = data
	grid_size = data.grid_size
	cell_size = data.cell_size
	_sync_pathfinder_settings()
	refresh_tile_walkability()
	renderer.build(grid_data)
	pathfinder.build(grid_data)
	board_changed.emit()


## Re-evaluates tile walkability across the board so uncovered non-obstacle blocks are walkable.
func refresh_tile_walkability() -> void:
	if grid_data == null:
		return
	var changed := false
	for tile: GridTileData in grid_data.get_all_tiles():
		var should_be_walkable := tile.terrain_type != GridTileData.TerrainType.OBSTACLE
		if tile.walkable != should_be_walkable:
			tile.walkable = should_be_walkable
			changed = true
	if changed and pathfinder != null:
		pathfinder.build(grid_data)


func rebuild_visuals_and_paths() -> void:
	renderer.build(grid_data)
	pathfinder.build(grid_data)
	board_changed.emit()


func place_tile(coord: Vector3i, terrain: GridTileData.TerrainType) -> bool:
	if grid_data == null or not grid_data.is_in_bounds(coord):
		return false
	grid_data.set_tile(GridData.create_default_tile(coord, terrain))
	rebuild_visuals_and_paths()
	return true


func remove_tile(coord: Vector3i) -> bool:
	if grid_data == null or not grid_data.has_tile(coord):
		return false
	grid_data.remove_tile(coord)
	rebuild_visuals_and_paths()
	return true


func paint_tile(coord: Vector3i, terrain: GridTileData.TerrainType) -> bool:
	if grid_data == null:
		return false
	var existing := grid_data.get_tile(coord)
	if existing == null:
		return false
	var updated := GridData.create_default_tile(coord, terrain)
	updated.occupant = existing.occupant
	grid_data.set_tile(updated)
	rebuild_visuals_and_paths()
	return true


func resize_board(new_size: Vector3i) -> void:
	var clamped := Vector3i(maxi(1, new_size.x), maxi(1, new_size.y), maxi(1, new_size.z))
	var next_data := GridData.new(clamped, cell_size, true)
	if grid_data != null:
		for tile: GridTileData in grid_data.get_all_tiles():
			if next_data.is_in_bounds(tile.coord):
				next_data.set_tile(tile)
	initialize_from_data(next_data)


func build_flat_board() -> void:
	var data := GridData.new(grid_size, cell_size, true)
	for x in grid_size.x:
		for z in grid_size.z:
			data.set_tile(GridData.create_default_tile(Vector3i(x, 0, z), GridTileData.TerrainType.GROUND))
	initialize_from_data(data)


func save_to_file(path: String) -> Error:
	if grid_data == null:
		return ERR_UNCONFIGURED
	var json_text := JSON.stringify(grid_data.to_dict(), "\t")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(json_text)
	return OK


func load_from_file(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var json_text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(json_text)
	if not (parsed is Dictionary):
		return ERR_PARSE_ERROR
	var loaded := GridData.from_dict(parsed as Dictionary)
	initialize_from_data(loaded)
	return OK


## Generates a sample 3D board with elevation steps, obstacles, water, and a stacked upper bridge.
func build_demo_board() -> void:
	var data := GridData.new(grid_size, cell_size, true)

	for x in grid_size.x:
		for z in grid_size.z:
			var terrain := GridTileData.TerrainType.GROUND
			var walkable := true
			var cost := 1.0
			var height := 0

			# Elevated corner plateau
			if x >= 2 and x <= 5 and z >= 2 and z <= 5:
				height = 1
				terrain = GridTileData.TerrainType.ELEVATED
			# Higher peak inside plateau
			if x >= 3 and x <= 4 and z >= 3 and z <= 4:
				height = 2
				terrain = GridTileData.TerrainType.ELEVATED

			# Water channel
			if x == 7 and z >= 3 and z <= 9:
				terrain = GridTileData.TerrainType.WATER
				cost = 2.0

			# Obstacle pillars
			if (x == 6 and z == 4) or (x == 8 and z == 7) or (x == 4 and z == 8):
				terrain = GridTileData.TerrainType.OBSTACLE
				walkable = false

			# Fill solid column up to `height` so terrain looks grounded
			for y in range(0, height + 1):
				var is_top := (y == height)
				var tile := GridTileData.new(
					Vector3i(x, y, z),
					terrain if is_top else GridTileData.TerrainType.GROUND,
					walkable,
					cost
				)
				data.set_tile(tile)

	# Add a true 3D stacked bridge at y = 2 spanning over the water channel
	if grid_size.y >= 3:
		for x in range(5, 10):
			var bridge_tile := GridTileData.new(
				Vector3i(x, 2, 6),
				GridTileData.TerrainType.ELEVATED,
				true,
				1.0
			)
			data.set_tile(bridge_tile)

	initialize_from_data(data)


func get_reachable_tiles(origin: Vector3i, max_cost: float) -> Array[Vector3i]:
	return pathfinder.get_reachable_tiles(origin, max_cost)


func find_path(from: Vector3i, to: Vector3i) -> Array[Vector3i]:
	return pathfinder.find_path(from, to)


func _on_picker_tile_hovered(coord: Vector3i) -> void:
	renderer.set_hovered(coord)
	tile_hovered.emit(coord, grid_data.get_tile(coord))


func _on_picker_tile_hover_exited() -> void:
	renderer.set_hovered(null)
	tile_hover_exited.emit()


func _on_picker_tile_clicked(coord: Vector3i, button_index: int) -> void:
	tile_clicked.emit(coord, button_index, grid_data.get_tile(coord))


func _on_picker_tile_face_clicked(coord: Vector3i, face_normal: Vector3i, button_index: int) -> void:
	tile_face_clicked.emit(coord, face_normal, button_index)


func _on_picker_empty_ground_clicked(coord: Vector3i, button_index: int) -> void:
	empty_ground_clicked.emit(coord, button_index)
