extends Node3D
## Interactive demo controller supporting Play (pathfinding) and Customize (3D board editing) modes.

enum EditTool {
	PLACE_STACK,
	REMOVE,
	PAINT,
}

enum ControlMode {
	KEYBOARD,
	MOUSE,
}

const SAVE_PATH := "user://custom_board.json"
const GridCharacterScript := preload("res://scripts/board/grid_character.gd")

@export var demo_move_budget: float = 5.0

@onready var grid_board: GridBoard = $GridBoard
@onready var camera_rig: CameraRig = $CameraRig
@onready var status_label: Label = $HUD/PanelContainer/MarginContainer/VBoxContainer/StatusLabel
@onready var mode_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ModeButton
@onready var control_mode_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ControlModeButton
@onready var view_mode_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ViewModeButton
@onready var reset_view_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/ControlsRow/ResetViewButton
@onready var customize_row: HBoxContainer = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow
@onready var tool_option: OptionButton = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/ToolOption
@onready var terrain_option: OptionButton = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/TerrainOption
@onready var size_x_spin: SpinBox = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SizeXSpin
@onready var size_y_spin: SpinBox = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SizeYSpin
@onready var size_z_spin: SpinBox = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/SizeZSpin
@onready var resize_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/CustomizeRow/ResizeButton
@onready var stage_row: HBoxContainer = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow
@onready var flat_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/FlatButton
@onready var demo_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/DemoButton
@onready var save_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/SaveButton
@onready var load_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/LoadButton
@onready var export_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/ExportButton
@onready var import_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/ImportButton
@onready var copy_json_button: Button = $HUD/PanelContainer/MarginContainer/VBoxContainer/StageRow/CopyJsonButton

var _selected_coord: Variant = null
var _reachable_set: Dictionary = {}
var _customize_mode: bool = false
var _control_mode: ControlMode = ControlMode.KEYBOARD
var _character: GridCharacterScript
var _cutout_radius: float = 0.0
var _stage_dialog: FileDialog
var _stage_dialog_mode: String = ""


func _ready() -> void:
	grid_board.tile_hovered.connect(_on_tile_hovered)
	grid_board.tile_hover_exited.connect(_on_tile_hover_exited)
	grid_board.tile_clicked.connect(_on_tile_clicked)
	grid_board.tile_face_clicked.connect(_on_tile_face_clicked)
	grid_board.empty_ground_clicked.connect(_on_empty_ground_clicked)
	grid_board.board_changed.connect(_on_board_changed)

	if view_mode_button != null and camera_rig != null:
		view_mode_button.pressed.connect(camera_rig.toggle_projection)
		camera_rig.projection_changed.connect(_on_projection_changed)
	if reset_view_button != null and camera_rig != null:
		reset_view_button.pressed.connect(camera_rig.reset_view)

	_character = GridCharacterScript.new()
	_character.name = "PlayerCharacter"
	add_child(_character)
	_character.setup(grid_board)
	_character.moved_to.connect(_on_character_moved_to)

	_setup_customizer_ui()
	grid_board.renderer.set_boundary_visible(false)
	_sync_control_mode()
	_refresh_nearby_walkable()
	_update_play_status()


func _setup_customizer_ui() -> void:
	if mode_button != null:
		mode_button.pressed.connect(_on_mode_toggled)
	if control_mode_button != null:
		control_mode_button.pressed.connect(_on_control_mode_toggled)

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
	if export_button != null:
		export_button.pressed.connect(_on_export_pressed)
	if import_button != null:
		import_button.pressed.connect(_on_import_pressed)
	if copy_json_button != null:
		copy_json_button.pressed.connect(_on_copy_json_pressed)

	_setup_stage_dialog()


func _setup_stage_dialog() -> void:
	_stage_dialog = FileDialog.new()
	_stage_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_stage_dialog.use_native_dialog = true
	_stage_dialog.filters = PackedStringArray(["*.json ; Stage JSON"])
	_stage_dialog.file_selected.connect(_on_stage_file_selected)
	$HUD.add_child(_stage_dialog)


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


func _process(delta: float) -> void:
	if _customize_mode or _character == null or not _character.visible:
		return

	if _control_mode == ControlMode.KEYBOARD:
		var input_2d := Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			input_2d.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			input_2d.y -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			input_2d.x += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			input_2d.x -= 1.0

		if input_2d != Vector2.ZERO and camera_rig != null:
			var wish := camera_rig.get_flat_right() * input_2d.x + camera_rig.get_flat_forward() * input_2d.y
			var step_dir := Vector2i.ZERO
			if absf(wish.x) >= absf(wish.z):
				step_dir = Vector2i(1 if wish.x >= 0.0 else -1, 0)
			else:
				step_dir = Vector2i(0, 1 if wish.z >= 0.0 else -1)
			_character.request_step(step_dir)

		if camera_rig != null and _character.is_moving():
			camera_rig.global_position = camera_rig.global_position.lerp(
				_character.global_position,
				minf(1.0, 8.0 * delta)
			)

	_update_character_occlusion(delta)


func _is_character_occluded(camera: Camera3D) -> bool:
	var collider_body := grid_board.renderer.get_collider_body()
	if collider_body == null:
		return false
	var space_state := get_world_3d().direct_space_state
	var view_dir := -camera.global_transform.basis.z
	var is_ortho := camera.projection == Camera3D.PROJECTION_ORTHOGONAL

	for offset: Vector3 in [Vector3(0.0, 0.7, 0.0), Vector3(0.0, 1.35, 0.0)]:
		var target_pos := _character.global_position + offset
		var ray_start: Vector3
		if is_ortho:
			var depth := (target_pos - camera.global_position).dot(view_dir)
			ray_start = target_pos - view_dir * maxf(0.1, depth)
		else:
			ray_start = camera.global_position

		var query := PhysicsRayQueryParameters3D.create(
			ray_start,
			target_pos,
			grid_board.renderer.collision_layer
		)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		var result := space_state.intersect_ray(query)
		if result.is_empty():
			continue
		if result.get("collider") != collider_body:
			continue
		var hit_coord: Variant = grid_board.renderer.get_coord_from_shape_index(result.get("shape", -1))
		if hit_coord is Vector3i and (hit_coord as Vector3i) != _character.current_coord:
			return true
	return false


func _update_character_occlusion(delta: float) -> void:
	if grid_board == null or grid_board.renderer == null:
		return
	if _character == null or not _character.visible:
		_cutout_radius = 0.0
		grid_board.renderer.update_character_cutout(false)
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return

	var occluded := _is_character_occluded(camera)
	var target_radius := GridRenderer.CUTOUT_RADIUS if occluded else 0.0
	_cutout_radius = lerpf(_cutout_radius, target_radius, minf(1.0, 12.0 * delta))

	var char_pos := _character.global_position + Vector3(0.0, 0.9, 0.0)
	var is_ortho := camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	grid_board.renderer.set_nearby_char_pos(char_pos, is_ortho)
	var char_feet_y := _character.global_position.y
	var cam_pos := camera.global_position
	var view_dir := -camera.global_transform.basis.z
	grid_board.renderer.update_character_cutout(
		_cutout_radius > 0.02,
		char_pos,
		char_feet_y,
		cam_pos,
		view_dir,
		is_ortho,
		_cutout_radius
	)


func _on_mode_toggled() -> void:
	_customize_mode = not _customize_mode
	_clear_selection()
	if customize_row != null:
		customize_row.visible = _customize_mode
	if stage_row != null:
		stage_row.visible = _customize_mode
	if control_mode_button != null:
		control_mode_button.visible = not _customize_mode
	if mode_button != null:
		mode_button.text = "Mode: Customize" if _customize_mode else "Mode: Play"

	if not _customize_mode:
		grid_board.refresh_tile_walkability()
	else:
		_cutout_radius = 0.0
		grid_board.renderer.update_character_cutout(false)
		grid_board.renderer.set_nearby_walkable({})

	grid_board.renderer.set_boundary_visible(_customize_mode)

	if _character != null:
		_character.set_active(not _customize_mode)

	_sync_control_mode()
	if _customize_mode:
		_update_status_text("Customize Mode: Left-click block face to apply tool | Right-click block to remove.")
	else:
		_refresh_nearby_walkable()
		_update_play_status()


func _on_control_mode_toggled() -> void:
	_control_mode = ControlMode.MOUSE if _control_mode == ControlMode.KEYBOARD else ControlMode.KEYBOARD
	if _character != null:
		_character.cancel_movement()
	grid_board.renderer.set_path([])
	_sync_control_mode()
	_update_play_status()


func _sync_control_mode() -> void:
	if control_mode_button != null:
		control_mode_button.text = "Control: Mouse" if _control_mode == ControlMode.MOUSE else "Control: Keyboard"
	if camera_rig != null:
		camera_rig.keyboard_pan_enabled = _customize_mode or (_control_mode == ControlMode.MOUSE)


func _on_board_changed() -> void:
	if _character != null and not _customize_mode:
		_character.snap_to_valid_tile()
		_refresh_nearby_walkable()


func _on_character_moved_to(coord: Vector3i) -> void:
	if not _customize_mode:
		_refresh_nearby_walkable()
		_update_play_status(coord)


func _refresh_nearby_walkable() -> void:
	if grid_board == null or grid_board.renderer == null or _character == null or not _character.visible:
		return
	var costs := grid_board.pathfinder.get_reachable_costs(_character.current_coord, 2.0, true)
	var color_map: Dictionary = {}
	for coord: Vector3i in costs.keys():
		var cost: float = costs[coord]
		if cost <= 0.01:
			color_map[coord] = Color(0.20, 0.90, 0.40, 0.36)
		elif cost <= 1.01:
			color_map[coord] = Color(0.60, 0.92, 0.25, 0.30)
		else:
			color_map[coord] = Color(0.98, 0.88, 0.20, 0.26)
	grid_board.renderer.set_nearby_walkable(color_map)


func _update_play_status(coord_override: Variant = null) -> void:
	var c: Vector3i = _character.current_coord if _character != null else Vector3i.ZERO
	if coord_override is Vector3i:
		c = coord_override
	if _control_mode == ControlMode.KEYBOARD:
		_update_status_text("Play (Keyboard): WASD / Arrows to move | Tile: %s" % c)
	else:
		_update_status_text("Play (Mouse): Left-click walkable tile to move | Right-click to stop | Tile: %s" % c)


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
	if _control_mode == ControlMode.MOUSE and _character != null and coord != _character.current_coord:
		var path := grid_board.find_path(_character.current_coord, coord)
		if not path.is_empty():
			grid_board.renderer.set_path(path)
			path_info = " | Path steps: %d" % (path.size() - 1)
		else:
			grid_board.renderer.set_path([])
			path_info = " | Blocked"
	elif _selected_coord != null and coord != _selected_coord:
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
		_update_play_status()


func _on_tile_clicked(coord: Vector3i, button_index: int, tile: GridTileData) -> void:
	if _customize_mode:
		return

	if _control_mode == ControlMode.MOUSE and _character != null:
		if button_index == MOUSE_BUTTON_RIGHT:
			_character.cancel_movement()
			grid_board.renderer.set_path([])
			_update_play_status()
			return
		if button_index == MOUSE_BUTTON_LEFT:
			if tile == null or not tile.walkable:
				return
			var path := grid_board.find_path(_character.current_coord, coord)
			if not path.is_empty():
				grid_board.renderer.set_path(path)
				_character.follow_path(path)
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


func _get_stages_dir() -> String:
	var stages_path := ProjectSettings.globalize_path("res://stages")
	if DirAccess.make_dir_recursive_absolute(stages_path) == OK:
		return stages_path
	var fallback := ProjectSettings.globalize_path("user://stages")
	DirAccess.make_dir_recursive_absolute(fallback)
	return fallback


func _on_export_pressed() -> void:
	_stage_dialog_mode = "export"
	_stage_dialog.title = "Export Stage Layout"
	_stage_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_stage_dialog.current_dir = _get_stages_dir()
	_stage_dialog.current_file = "stage_01.json"
	_stage_dialog.popup_centered_ratio(0.6)


func _on_import_pressed() -> void:
	_stage_dialog_mode = "import"
	_stage_dialog.title = "Import Stage Layout"
	_stage_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_stage_dialog.current_dir = _get_stages_dir()
	_stage_dialog.current_file = ""
	_stage_dialog.popup_centered_ratio(0.6)


func _on_stage_file_selected(path: String) -> void:
	if _stage_dialog_mode == "export":
		var target_path := path if path.to_lower().ends_with(".json") else path + ".json"
		var err := grid_board.save_to_file(target_path)
		if err == OK:
			_update_status_text("Exported stage to %s" % target_path)
		else:
			_update_status_text("Export failed (error %d)" % err)
	elif _stage_dialog_mode == "import":
		var err := grid_board.load_from_file(path)
		if err == OK:
			_clear_selection()
			_sync_size_spinboxes()
			_update_status_text("Imported stage from %s" % path)
		else:
			_update_status_text("Import failed (error %d)" % err)


func _on_copy_json_pressed() -> void:
	if grid_board == null or grid_board.grid_data == null:
		return
	var json_text := JSON.stringify(grid_board.grid_data.to_dict(), "\t")
	DisplayServer.clipboard_set(json_text)
	_update_status_text("Copied board JSON (%d tiles) to clipboard." % grid_board.grid_data.get_all_tiles().size())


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
