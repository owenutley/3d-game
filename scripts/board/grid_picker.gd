class_name GridPicker
extends Node3D
## Converts mouse screen coordinates into 3D grid Vector3i hover and click signals.

signal tile_hovered(coord: Vector3i)
signal tile_hover_exited
signal tile_clicked(coord: Vector3i, button_index: int)
signal tile_face_clicked(coord: Vector3i, face_normal: Vector3i, button_index: int)
signal empty_ground_clicked(coord: Vector3i, button_index: int)

@export var ray_length: float = 200.0
@export var collision_mask: int = 1
@export var click_drag_threshold: float = 6.0

var grid_renderer: GridRenderer
var _last_hovered: Variant = null
var _press_positions: Dictionary = {}


func _unhandled_input(event: InputEvent) -> void:
	if grid_renderer == null:
		return

	if event is InputEventMouseMotion:
		_update_hover((event as InputEventMouseMotion).position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_press_positions[mb.button_index] = mb.position
			elif _press_positions.has(mb.button_index):
				var start_pos: Vector2 = _press_positions[mb.button_index]
				_press_positions.erase(mb.button_index)
				if mb.position.distance_to(start_pos) <= click_drag_threshold:
					var hit_info := _raycast_hit(mb.position)
					if not hit_info.is_empty():
						var coord: Vector3i = hit_info["coord"]
						var normal: Vector3i = hit_info["normal"]
						tile_clicked.emit(coord, mb.button_index)
						tile_face_clicked.emit(coord, normal, mb.button_index)
					else:
						var ground_coord: Variant = _raycast_ground_plane(mb.position)
						if ground_coord != null:
							empty_ground_clicked.emit(ground_coord, mb.button_index)


func _update_hover(screen_pos: Vector2) -> void:
	var hit: Variant = _raycast_tile(screen_pos)
	if hit == _last_hovered:
		return
	_last_hovered = hit
	if hit == null:
		tile_hover_exited.emit()
	else:
		tile_hovered.emit(hit)


func _raycast_tile(screen_pos: Vector2) -> Variant:
	var hit_info := _raycast_hit(screen_pos)
	if hit_info.is_empty():
		return null
	return hit_info["coord"]


func _raycast_hit(screen_pos: Vector2) -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	if camera == null or grid_renderer == null:
		return {}

	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)

	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * ray_length, collision_mask)
	query.collide_with_areas = false
	query.collide_with_bodies = true

	var space_state := get_world_3d().direct_space_state
	var result := space_state.intersect_ray(query)
	if result.is_empty():
		return {}

	if result.get("collider") != grid_renderer.get_collider_body():
		return {}

	var coord: Variant = grid_renderer.get_coord_from_shape_index(result.get("shape", -1))
	if coord == null:
		return {}

	var raw_normal: Vector3 = result.get("normal", Vector3.UP)
	var face_normal := Vector3i(roundi(raw_normal.x), roundi(raw_normal.y), roundi(raw_normal.z))
	return {"coord": coord, "normal": face_normal}


func _raycast_ground_plane(screen_pos: Vector2) -> Variant:
	var camera := get_viewport().get_camera_3d()
	if camera == null or grid_renderer == null:
		return null
	var grid_data := grid_renderer.get_grid_data()
	if grid_data == null:
		return null

	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	var base_plane := Plane(Vector3.UP, 0.0)
	var hit_pos: Variant = base_plane.intersects_ray(origin, direction)
	if hit_pos == null:
		return null

	var coord := grid_data.world_to_grid(hit_pos as Vector3)
	coord.y = 0
	if not grid_data.is_in_bounds(coord):
		return null
	return coord
