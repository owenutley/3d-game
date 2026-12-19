extends Node3D
## Interactive demo controller supporting Play (pathfinding) and Customize (3D board editing) modes.

enum EditTool {
	PLACE_STACK,
	REMOVE,
	PAINT,
}

const SAVE_PATH := "user://custom_board.json"

@export var demo_move_budget: float = 5.0

@onready var grid_board: GridBoard = $GridBoard
@onready var camera_rig: CameraRig = $CameraRig
@onready var status_label: Label = $HUD/PanelContainer/MarginContainer/VBoxContainer/StatusLabel
@onready var mode_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ModeButton
@onready var view_mode_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ViewModeButton
@onready var reset_view_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ResetViewButton
@onready var customize_row: HBoxContainer = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow
@onready var tool_option: OptionButton = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/ToolOption
@onready var terrain_option: OptionButton = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/TerrainOption
@onready var size_x_spin: SpinBox = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SizeXSpin
@onready var size_y_spin: SpinBox = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SizeYSpin
@onready var size_z_spin: SpinBox = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SizeZSpin
@onready var resize_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/ResizeButton
@onready var flat_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/FlatButton
@onready var demo_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/DemoButton
@onready var save_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SaveButton
@onready var load_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/LoadButton

var _selected_coord: Variant = null
var _reachable_set: Dictionary = {}
var _customize_mode: bool = false


func _ready() -> void:
	grid_board.tile_hovered.connect(_on_tile_hovered)
	grid_board.tile_hover_exited.connect(_on_tile_hover_exited)
	grid_board.tile_clicked.connect(_on_tile_clicked)
	grid_board.tile_face_clicked.connect(_on_tile_face_clicked)
	grid_board.empty_ground_clicked.connect(_on_empty_ground_clicked)

	if view_mode_button != null and camera_rig != null:
		view_mode_button.pressed.connect(camera_rig.toggle_projection)
		camera_rig.projection_changed.connect(_on_projection_changed)
	if reset_view_button != null and camera_rig != null:
		reset_view_button.pressed.connect(camera_rig.reset_view)

	_setup_customizer_ui()
	_update_status_text("Hover a tile to inspect. Left-click a walkable tile to preview range & path.")


func _setup_customizer_ui() -> void:
	if mode_button != null:
		mode_button.pressed.connect(_on_mode_toggled)

	if tool_option != null:
		tool_option.add_item("Place / Stack", EditTool.PLACE_STACK)
		tool_option.add_item("Remove", EditTool.REMOVE)
		tool_option.add_item("Paint", EditTool.PAINT)

	if terrain_option != null:
		for t_name: String in GridTileData.TerrainType.keys():
			terrain_option.add_item(t_name.capitalize(), GridTileData.TerrainType[t_name])

	_sync_size_spinboxes()

	if resize_button != null:
		resize_button.pressed.connect(_on_resize_pressed)
	if flat_button != null:
		flat_button.pressed.connect(_on_flat_pressed)
	if demo_button != null:
		demo_button.pressed.connect(_on_demo_pressed)
	if save_button != null:
		save_button.pressed.connect(_on_save_pressed)
	if load_button != null:
		load_button.pressed.connect(_on_load_pressed)


func _sync_size_spinboxes() -> void:
	if grid_board == null or grid_board.grid_data == null:
		return
	var gs := grid_board.grid_data.grid_size
	if size_x_spin != null:
		size_x_spin.value = gs.x
	if size_y_spin != null:
		size_y_spin.value = gs.y
	if size_z_spin != null:
		size_z_spin.value = gs.z


func _on_mode_toggled() -> void:
	_customize_mode = not _customize_mode
	_clear_selection()
	if customize_row != null:
		customize_row.visible = _customize_mode
	if mode_button != null:
		mode_button.text = "Mode: Customize" if _customize_mode else "Mode: Play"
	if _customize_mode:
		_update_status_text("Customize Mode: Left-click block face to apply tool | Right-click block to remove.")
	else:
		_update_status_text("Play Mode: Left-click a walkable tile to preview range & path.")


func _on_tile_hovered(coord: Vector3i, tile: GridTileData) -> void:
	var terrain_name := "Unknown"
	var walkable_text := "No"
	var cost_text := "-"
	if tile != null:
		terrain_name = GridTileData.TerrainType.keys()[tile.terrain_type]
		walkable_text = "Yes" if tile.walkable else "No"
		cost_text = str(tile.move_cost)

	if _customize_mode:
		_update_status_text("Hover: %s | Terrain: %s | Left-click: Apply | Right-click: Remove" % [coord, terrain_name])
		return

	var path_info := ""
	if _selected_coord != null and coord != _selected_coord:
		var path := grid_board.find_path(_selected_coord, coord)
		if _reachable_set.has(coord) and not path.is_empty():
			grid_board.renderer.set_path(path)
			path_info = " | Path steps: %d" % (path.size() - 1)
		else:
			grid_board.renderer.set_path([])
			path_info = " | Out of range" if not path.is_empty() else " | Blocked"

	_update_status_text(
		"Hover: %s | Terrain: %s | Walkable: %s | Cost: %s%s"
		% [coord, terrain_name, walkable_text, cost_text, path_info]
	)


func _on_tile_hover_exited() -> void:
	grid_board.renderer.set_path([])
	if _customize_mode:
		_update_status_text("Customize Mode: Left-click block face to apply tool | Right-click block to remove.")
	elif _selected_coord != null:
		_update_status_text("Selected: %s (Left-click another tile or Right-click to clear)" % _selected_coord)
	else:
		_update_status_text("Hover a tile to inspect. Left-click a walkable tile to preview range & path.")


func _on_tile_clicked(coord: Vector3i, button_index: int, tile: GridTileData) -> void:
	if _customize_mode:
		return

	if button_index == MOUSE_BUTTON_RIGHT:
		_clear_selection()
		return

	if button_index == MOUSE_BUTTON_LEFT:
		if tile == null or not tile.walkable:
			_clear_selection()
			return

		_selected_coord = coord
		grid_board.renderer.set_selected(coord)
		var reachable := grid_board.get_reachable_tiles(coord, demo_move_budget)
		_reachable_set.clear()
		for r in reachable:
			_reachable_set[r] = true
		grid_board.renderer.set_move_range(reachable)
		grid_board.renderer.set_path([])
		_update_status_text("Selected: %s | Reachable tiles: %d" % [coord, reachable.size()])


func _on_tile_face_clicked(coord: Vector3i, face_normal: Vector3i, button_index: int) -> void:
	if not _customize_mode:
		return

	if button_index == MOUSE_BUTTON_RIGHT:
		if grid_board.remove_tile(coord):
			_update_status_text("Removed block at %s" % coord)
		return

	if button_index == MOUSE_BUTTON_LEFT:
		var tool_id := tool_option.get_selected_id() if tool_option != null else EditTool.PLACE_STACK
		var terrain := (
			terrain_option.get_selected_id() as GridTileData.TerrainType
			if terrain_option != null
			else GridTileData.TerrainType.GROUND
		)

		match tool_id:
			EditTool.PLACE_STACK:
				var target := coord + face_normal
				if grid_board.place_tile(target, terrain):
					_update_status_text("Placed block at %s" % target)
				else:
					_update_status_text("Cannot place at %s (out of bounds)" % target)
			EditTool.REMOVE:
				if grid_board.remove_tile(coord):
					_update_status_text("Removed block at %s" % coord)
			EditTool.PAINT:
				if grid_board.paint_tile(coord, terrain):
					_update_status_text("Painted %s" % coord)


func _on_empty_ground_clicked(coord: Vector3i, button_index: int) -> void:
	if not _customize_mode or button_index != MOUSE_BUTTON_LEFT:
		return
	var tool_id := tool_option.get_selected_id() if tool_option != null else EditTool.PLACE_STACK
	if tool_id == EditTool.PLACE_STACK:
		var terrain := (
			terrain_option.get_selected_id() as GridTileData.TerrainType
			if terrain_option != null
			else GridTileData.TerrainType.GROUND
		)
		if grid_board.place_tile(coord, terrain):
			_update_status_text("Placed base block at %s" % coord)


func _on_resize_pressed() -> void:
	var new_size := Vector3i(
		int(size_x_spin.value),
		int(size_y_spin.value),
		int(size_z_spin.value)
	)
	grid_board.resize_board(new_size)
	_clear_selection()
	_update_status_text("Resized board to %s" % new_size)


func _on_flat_pressed() -> void:
	grid_board.build_flat_board()
	_clear_selection()
	_update_status_text("Generated flat board.")


func _on_demo_pressed() -> void:
	grid_board.build_demo_board()
	_clear_selection()
	_sync_size_spinboxes()
	_update_status_text("Loaded demo board.")


func _on_save_pressed() -> void:
	var err := grid_board.save_to_file(SAVE_PATH)
	if err == OK:
		_update_status_text("Saved board to %s" % SAVE_PATH)
	else:
		_update_status_text("Save failed (error %d)" % err)


func _on_load_pressed() -> void:
	var err := grid_board.load_from_file(SAVE_PATH)
	if err == OK:
		_clear_selection()
		_sync_size_spinboxes()
		_update_status_text("Loaded board from %s" % SAVE_PATH)
	else:
		_update_status_text("No saved board found at %s (error %d)" % [SAVE_PATH, err])


func _clear_selection() -> void:
	_selected_coord = null
	_reachable_set.clear()
	grid_board.renderer.set_selected(null)
	grid_board.renderer.set_move_range([])
	grid_board.renderer.set_path([])


func _update_status_text(text: String) -> void:
	if status_label != null:
		status_label.text = text


func _on_projection_changed(is_orthographic: bool) -> void:
	if view_mode_button != null:
		view_mode_button.text = "View: Orthographic" if is_orthographic else "View: Perspective"
