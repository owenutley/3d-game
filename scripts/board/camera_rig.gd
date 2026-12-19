class_name CameraRig
extends Node3D
## Tactical orbit/pan/zoom camera rig with mouse-driven perspective & projection controls.

signal projection_changed(is_orthographic: bool)

@export var move_speed: float = 16.0
@export var orbit_sensitivity: float = 0.006
@export var pan_sensitivity: float = 0.03
@export var zoom_step: float = 2.0
@export var min_zoom: float = 8.0
@export var max_zoom: float = 48.0
@export var min_pitch_deg: float = -85.0
@export var max_pitch_deg: float = -10.0
@export var initial_distance: float = 24.0
@export var initial_yaw_deg: float = 45.0
@export var initial_pitch_deg: float = -48.0
@export var initial_fov_deg: float = 55.0
@export var left_drag_orbit: bool = true
@export var drag_threshold: float = 6.0
@export var keyboard_pan_enabled: bool = true

var camera: Camera3D
var is_orthographic: bool = false
var fov_deg: float = 55.0

var _yaw: float = 0.0
var _pitch: float = 0.0
var _target_yaw: float = 0.0
var _target_pitch: float = 0.0
var _distance: float = 24.0
var _target_distance: float = 24.0

var _right_down: bool = false
var _left_down: bool = false
var _left_press_pos: Vector2 = Vector2.ZERO
var _orbiting: bool = false
var _panning: bool = false


func _ready() -> void:
	fov_deg = initial_fov_deg
	_reset_angles_and_distance()

	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		add_child(camera)
	camera.current = true
	_update_camera_transform()


func reset_view() -> void:
	global_position = Vector3.ZERO
	fov_deg = initial_fov_deg
	_reset_angles_and_distance()
	_update_camera_transform()


func toggle_projection() -> void:
	is_orthographic = not is_orthographic
	_update_camera_transform()
	projection_changed.emit(is_orthographic)


func _reset_angles_and_distance() -> void:
	_yaw = deg_to_rad(initial_yaw_deg)
	_pitch = deg_to_rad(initial_pitch_deg)
	_target_yaw = _yaw
	_target_pitch = _pitch
	_distance = clampf(initial_distance, min_zoom, max_zoom)
	_target_distance = _distance


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_right_down = mb.pressed
			_orbiting = _right_down
		elif mb.button_index == MOUSE_BUTTON_LEFT and left_drag_orbit:
			_left_down = mb.pressed
			if mb.pressed:
				_left_press_pos = mb.position
			else:
				_orbiting = _right_down
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if mb.ctrl_pressed and not is_orthographic:
				fov_deg = clampf(fov_deg - 3.0, 30.0, 90.0)
			else:
				_target_distance = clampf(_target_distance - zoom_step, min_zoom, max_zoom)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.ctrl_pressed and not is_orthographic:
				fov_deg = clampf(fov_deg + 3.0, 30.0, 90.0)
			else:
				_target_distance = clampf(_target_distance + zoom_step, min_zoom, max_zoom)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _left_down and left_drag_orbit and not _orbiting:
			if mm.position.distance_to(_left_press_pos) > drag_threshold:
				_orbiting = true

		if _orbiting:
			_target_yaw -= mm.relative.x * orbit_sensitivity
			_target_pitch = clampf(
				_target_pitch - mm.relative.y * orbit_sensitivity,
				deg_to_rad(min_pitch_deg),
				deg_to_rad(max_pitch_deg)
			)
		elif _panning:
			var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
			var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
			var scale_factor := _distance * 0.05
			global_position -= right * mm.relative.x * pan_sensitivity * scale_factor
			global_position -= forward * mm.relative.y * pan_sensitivity * scale_factor


func get_flat_right() -> Vector3:
	return Vector3(cos(_yaw), 0.0, -sin(_yaw))


func get_flat_forward() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


func _process(delta: float) -> void:
	var pan_input := Vector2.ZERO
	if keyboard_pan_enabled:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			pan_input.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			pan_input.y -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			pan_input.x += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			pan_input.x -= 1.0

	if pan_input != Vector2.ZERO:
		pan_input = pan_input.normalized()
		var right := get_flat_right()
		var forward := get_flat_forward()
		global_position += (right * pan_input.x + forward * pan_input.y) * move_speed * delta

	if Input.is_key_pressed(KEY_Q):
		_target_yaw += 1.8 * delta
	if Input.is_key_pressed(KEY_E):
		_target_yaw -= 1.8 * delta

	var smooth := minf(1.0, 14.0 * delta)
	_yaw = lerpf(_yaw, _target_yaw, smooth)
	_pitch = lerpf(_pitch, _target_pitch, smooth)
	_distance = lerpf(_distance, _target_distance, smooth)
	_update_camera_transform()


func _update_camera_transform() -> void:
	if camera == null:
		return

	if is_orthographic:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = _distance * 0.85
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = fov_deg

	var offset := Vector3(
		sin(_yaw) * cos(_pitch),
		-sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * _distance
	camera.position = offset
	camera.look_at(global_position, Vector3.UP)
