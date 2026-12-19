class_name GridCharacter
extends Node3D
## Controllable 3D character that moves across walkable GridBoard tiles.

signal moved_to(coord: Vector3i)

const SILHOUETTE_SHADER := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform vec4 silhouette_color : source_color = vec4(0.25, 0.88, 1.0, 0.50);

void fragment() {
	float scene_depth = texture(depth_texture, SCREEN_UV).r;
	// Godot 4 uses Reverse-Z (1.0 = near, 0.0 = far). Discard when visible in front.
	if (FRAGCOORD.z >= scene_depth - 0.0005) {
		discard;
	}
	float fresnel = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.6);
	ALBEDO = silhouette_color.rgb;
	ALPHA = mix(silhouette_color.a * 0.45, silhouette_color.a, fresnel);
}
"""

@export var base_move_speed: float = 6.5
@export var turn_speed: float = 14.0
@export var step_arc_height: float = 0.45

var grid_board: GridBoard
var current_coord: Vector3i = Vector3i.ZERO
var _is_moving: bool = false
var _move_from: Vector3 = Vector3.ZERO
var _move_to: Vector3 = Vector3.ZERO
var _move_progress: float = 0.0
var _move_duration: float = 0.25
var _target_coord: Vector3i = Vector3i.ZERO
var _path_queue: Array[Vector3i] = []
var _target_yaw: float = 0.0
var _visual_root: Node3D


func _ready() -> void:
	_build_visuals()


func _build_visuals() -> void:
	if _visual_root != null:
		return

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	# Shadow/base ring on the tile surface
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.55
	base_mesh.bottom_radius = 0.55
	base_mesh.height = 0.06
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.1, 0.85, 0.95, 0.85)
	base_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	base_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	base_mesh.material = base_mat
	var base_inst := MeshInstance3D.new()
	base_inst.mesh = base_mesh
	base_inst.position = Vector3(0.0, 0.03, 0.0)
	_visual_root.add_child(base_inst)

	var sil_shader := Shader.new()
	sil_shader.code = SILHOUETTE_SHADER
	var sil_mat := ShaderMaterial.new()
	sil_mat.shader = sil_shader

	# Body
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.36
	body_mesh.height = 1.05
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.2, 0.58, 0.95)
	body_mat.roughness = 0.45
	body_mat.next_pass = sil_mat
	body_mesh.material = body_mat
	var body_inst := MeshInstance3D.new()
	body_inst.mesh = body_mesh
	body_inst.position = Vector3(0.0, 0.58, 0.0)
	_visual_root.add_child(body_inst)

	# Head
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.28
	head_mesh.height = 0.56
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.95, 0.82, 0.68)
	head_mat.roughness = 0.5
	head_mat.next_pass = sil_mat
	head_mesh.material = head_mat
	var head_inst := MeshInstance3D.new()
	head_inst.mesh = head_mesh
	head_inst.position = Vector3(0.0, 1.32, 0.0)
	_visual_root.add_child(head_inst)

	# Forward-facing visor so facing direction is always clear
	var visor_mesh := BoxMesh.new()
	visor_mesh.size = Vector3(0.38, 0.14, 0.18)
	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.12, 0.16, 0.22)
	visor_mat.roughness = 0.25
	visor_mesh.material = visor_mat
	var visor_inst := MeshInstance3D.new()
	visor_inst.mesh = visor_mesh
	visor_inst.position = Vector3(0.0, 1.34, 0.22)
	_visual_root.add_child(visor_inst)


func setup(board: GridBoard) -> void:
	grid_board = board
	snap_to_valid_tile()


func set_active(active: bool) -> void:
	visible = active
	if not active:
		cancel_movement()
		_clear_occupant()
	else:
		snap_to_valid_tile()


func is_moving() -> bool:
	return _is_moving or not _path_queue.is_empty()


func cancel_movement() -> void:
	_path_queue.clear()
	if _is_moving and grid_board != null and grid_board.grid_data != null:
		# Finish snapping cleanly to target if mid-step
		_finish_step()


func snap_to_valid_tile() -> void:
	if grid_board == null or grid_board.grid_data == null:
		return

	var data := grid_board.grid_data
	if not data.is_standable(current_coord):
		var found: Variant = _find_spawn_coord(data)
		if found == null:
			visible = false
			return
		current_coord = found as Vector3i

	_is_moving = false
	_path_queue.clear()
	global_position = data.grid_to_surface_world(current_coord)
	_set_occupant(current_coord)


func _find_spawn_coord(data: GridData) -> Variant:
	var best: Variant = null
	var best_score := INF
	for tile: GridTileData in data.get_all_tiles():
		if not data.is_standable(tile.coord):
			continue
		var score := float(tile.coord.x + tile.coord.z) + float(tile.coord.y) * 0.1
		if score < best_score:
			best_score = score
			best = tile.coord
	return best


func request_step(dir_xz: Vector2i) -> void:
	if not visible or dir_xz == Vector2i.ZERO or _is_moving:
		return
	_path_queue.clear()
	_try_start_step_in_dir(dir_xz)


func follow_path(path: Array[Vector3i]) -> void:
	if not visible or path.is_empty():
		return
	_path_queue.clear()
	for coord in path:
		if coord != current_coord:
			_path_queue.append(coord)

	if not _is_moving and not _path_queue.is_empty():
		var next_coord: Vector3i = _path_queue.pop_front()
		_start_step_to(next_coord)


func _process(delta: float) -> void:
	if not visible:
		return

	if _visual_root != null:
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, _target_yaw, minf(1.0, turn_speed * delta))

	if not _is_moving:
		return

	_move_progress += delta / maxf(0.01, _move_duration)
	if _move_progress >= 1.0:
		_finish_step()
		if not _path_queue.is_empty():
			var next_coord: Vector3i = _path_queue.pop_front()
			_start_step_to(next_coord)
		return

	var t := _move_progress
	var pos := _move_from.lerp(_move_to, t)
	var height_diff := absf(_move_to.y - _move_from.y)
	var arc := step_arc_height * (1.0 + height_diff * 0.35)
	pos.y += sin(t * PI) * arc
	global_position = pos


func _try_start_step_in_dir(dir_xz: Vector2i) -> bool:
	if grid_board == null or grid_board.grid_data == null:
		return false

	var data := grid_board.grid_data
	var nx := current_coord.x + dir_xz.x
	var nz := current_coord.z + dir_xz.y

	var best_coord: Variant = null
	var best_dy_abs := 999
	for dy in range(-grid_board.max_step_down, grid_board.max_step_up + 1):
		var candidate := Vector3i(nx, current_coord.y + dy, nz)
		if data.has_clear_step(current_coord, candidate):
			var dy_abs := absi(dy)
			if dy_abs < best_dy_abs or (dy_abs == best_dy_abs and dy > 0):
				best_dy_abs = dy_abs
				best_coord = candidate

	if best_coord == null:
		# Still face the attempted direction so controls feel responsive
		var look_vec := Vector3(dir_xz.x, 0.0, dir_xz.y)
		_target_yaw = atan2(look_vec.x, look_vec.z)
		return false

	return _start_step_to(best_coord as Vector3i)


func _start_step_to(target: Vector3i) -> bool:
	if grid_board == null or grid_board.grid_data == null:
		return false
	var data := grid_board.grid_data
	var tile := data.get_tile(target)
	if tile == null or not data.is_standable(target):
		return false

	_clear_occupant()
	_target_coord = target
	_move_from = global_position
	_move_to = data.grid_to_surface_world(target)

	var flat_delta := Vector3(_move_to.x - _move_from.x, 0.0, _move_to.z - _move_from.z)
	if flat_delta.length_squared() > 0.001:
		_target_yaw = atan2(flat_delta.x, flat_delta.z)

	var dist := maxf(0.1, _move_from.distance_to(_move_to))
	var speed := base_move_speed / maxf(0.5, tile.move_cost)
	_move_duration = dist / speed
	_move_progress = 0.0
	_is_moving = true
	return true


func _finish_step() -> void:
	_is_moving = false
	_move_progress = 0.0
	current_coord = _target_coord
	if grid_board != null and grid_board.grid_data != null:
		global_position = grid_board.grid_data.grid_to_surface_world(current_coord)
	_set_occupant(current_coord)
	moved_to.emit(current_coord)


func _set_occupant(coord: Vector3i) -> void:
	if grid_board == null or grid_board.grid_data == null:
		return
	var tile := grid_board.grid_data.get_tile(coord)
	if tile != null:
		tile.occupant = self


func _clear_occupant() -> void:
	if grid_board == null or grid_board.grid_data == null:
		return
	var tile := grid_board.grid_data.get_tile(current_coord)
	if tile != null and tile.occupant == self:
		tile.occupant = null
