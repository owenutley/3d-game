class_name GridRenderer
extends Node3D
## Renders 3D grid tiles and highlight overlays using MultiMeshInstance3D.

const TERRAIN_COLORS := {
	GridTileData.TerrainType.GROUND: Color(0.28, 0.34, 0.30),
	GridTileData.TerrainType.ELEVATED: Color(0.38, 0.42, 0.36),
	GridTileData.TerrainType.OBSTACLE: Color(0.22, 0.22, 0.26),
	GridTileData.TerrainType.WATER: Color(0.16, 0.38, 0.56),
	GridTileData.TerrainType.HAZARD: Color(0.55, 0.22, 0.18),
}

const HIGHLIGHT_HOVER := Color(1.0, 0.95, 0.45, 0.65)
const HIGHLIGHT_SELECTED := Color(0.2, 0.95, 1.0, 0.75)
const HIGHLIGHT_MOVE := Color(0.25, 0.55, 1.0, 0.45)
const HIGHLIGHT_ATTACK := Color(1.0, 0.25, 0.25, 0.45)
const HIGHLIGHT_PATH := Color(0.3, 1.0, 0.45, 0.85)

@export var tile_gap: float = 0.06
@export var collision_layer: int = 1

var _grid_data: GridData
var _tiles_mmi: MultiMeshInstance3D
var _highlights_mmi: MultiMeshInstance3D
var _boundary_mesh: MeshInstance3D
var _boundary_outline: MeshInstance3D
var _collider_body: StaticBody3D

# Maps PhysicsServer / StaticBody3D shape owner_id -> Vector3i
var _owner_to_coord: Dictionary = {}

# Current highlight state
var _hovered_coord: Variant = null
var _selected_coord: Variant = null
var _move_range: Array[Vector3i] = []
var _attack_range: Array[Vector3i] = []
var _path_coords: Array[Vector3i] = []


func _ready() -> void:
	_setup_nodes()


func _setup_nodes() -> void:
	if _tiles_mmi == null:
		_tiles_mmi = MultiMeshInstance3D.new()
		_tiles_mmi.name = "TilesMultiMesh"
		add_child(_tiles_mmi)

	if _highlights_mmi == null:
		_highlights_mmi = MultiMeshInstance3D.new()
		_highlights_mmi.name = "HighlightsMultiMesh"
		add_child(_highlights_mmi)

	if _boundary_mesh == null:
		_boundary_mesh = MeshInstance3D.new()
		_boundary_mesh.name = "BoardBoundaryVolume"
		add_child(_boundary_mesh)

	if _boundary_outline == null:
		_boundary_outline = MeshInstance3D.new()
		_boundary_outline.name = "BoardBoundaryOutline"
		add_child(_boundary_outline)

	if _collider_body == null:
		_collider_body = StaticBody3D.new()
		_collider_body.name = "GridCollider"
		_collider_body.collision_layer = collision_layer
		_collider_body.collision_mask = 0
		add_child(_collider_body)


## Rebuilds the tile MultiMesh and collision shapes from `grid_data`.
func build(grid_data: GridData) -> void:
	_setup_nodes()
	_grid_data = grid_data
	_rebuild_tiles()
	_rebuild_colliders()
	_rebuild_boundary()
	_refresh_highlights()


func set_boundary_visible(is_visible: bool) -> void:
	if _boundary_mesh != null:
		_boundary_mesh.visible = is_visible
	if _boundary_outline != null:
		_boundary_outline.visible = is_visible


func get_coord_from_shape_index(shape_idx: int) -> Variant:
	var owner_id := _collider_body.shape_find_owner(shape_idx)
	return _owner_to_coord.get(owner_id, null)


func get_collider_body() -> StaticBody3D:
	return _collider_body


func get_grid_data() -> GridData:
	return _grid_data


func set_hovered(coord: Variant) -> void:
	if _hovered_coord == coord:
		return
	_hovered_coord = coord
	_refresh_highlights()


func set_selected(coord: Variant) -> void:
	if _selected_coord == coord:
		return
	_selected_coord = coord
	_refresh_highlights()


func set_move_range(coords: Array[Vector3i]) -> void:
	_move_range = coords
	_refresh_highlights()


func set_attack_range(coords: Array[Vector3i]) -> void:
	_attack_range = coords
	_refresh_highlights()


func set_path(coords: Array[Vector3i]) -> void:
	_path_coords = coords
	_refresh_highlights()


func clear_highlights() -> void:
	_hovered_coord = null
	_selected_coord = null
	_move_range.clear()
	_attack_range.clear()
	_path_coords.clear()
	_refresh_highlights()


func _rebuild_tiles() -> void:
	var tiles := _grid_data.get_all_tiles()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true

	var box := BoxMesh.new()
	var cs := _grid_data.cell_size
	box.size = Vector3(
		maxf(0.1, cs.x - tile_gap),
		maxf(0.1, cs.y - tile_gap),
		maxf(0.1, cs.z - tile_gap)
	)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	box.material = mat

	mm.mesh = box
	mm.instance_count = tiles.size()

	for i in tiles.size():
		var tile: GridTileData = tiles[i]
		var world_pos := _grid_data.grid_to_world(tile.coord)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, world_pos))

		var base_color: Color = TERRAIN_COLORS.get(tile.terrain_type, Color.GRAY)
		# Subtle checkerboard contrast for readability
		if (tile.coord.x + tile.coord.z) % 2 == 1:
			base_color = base_color.darkened(0.10)
		if tile.coord.y > 0:
			base_color = base_color.lightened(minf(0.25, tile.coord.y * 0.07))
		mm.set_instance_color(i, base_color)

	_tiles_mmi.multimesh = mm


func _rebuild_colliders() -> void:
	for owner_id in _collider_body.get_shape_owners():
		_collider_body.remove_shape_owner(owner_id)
	_owner_to_coord.clear()

	var tiles := _grid_data.get_all_tiles()
	var shape := BoxShape3D.new()
	shape.size = _grid_data.cell_size

	for tile in tiles:
		var owner_id := _collider_body.create_shape_owner(self)
		var xform := Transform3D(Basis.IDENTITY, _grid_data.grid_to_world(tile.coord))
		_collider_body.shape_owner_set_transform(owner_id, xform)
		_collider_body.shape_owner_add_shape(owner_id, shape)
		_owner_to_coord[owner_id] = tile.coord


func _refresh_highlights() -> void:
	if _grid_data == null:
		return

	var entries: Array[Dictionary] = []

	for coord in _move_range:
		if _grid_data.has_tile(coord):
			entries.append({"coord": coord, "color": HIGHLIGHT_MOVE, "lift": 0.02, "scale": 0.90})

	for coord in _attack_range:
		if _grid_data.has_tile(coord):
			entries.append({"coord": coord, "color": HIGHLIGHT_ATTACK, "lift": 0.03, "scale": 0.86})

	for coord in _path_coords:
		if _grid_data.has_tile(coord):
			entries.append({"coord": coord, "color": HIGHLIGHT_PATH, "lift": 0.05, "scale": 0.55})

	if _selected_coord != null and _grid_data.has_tile(_selected_coord):
		entries.append({"coord": _selected_coord, "color": HIGHLIGHT_SELECTED, "lift": 0.04, "scale": 0.94})

	if _hovered_coord != null and _grid_data.has_tile(_hovered_coord):
		entries.append({"coord": _hovered_coord, "color": HIGHLIGHT_HOVER, "lift": 0.06, "scale": 0.96})

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true

	var box := BoxMesh.new()
	var cs := _grid_data.cell_size
	box.size = Vector3(cs.x, 0.05, cs.z)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat

	mm.mesh = box
	mm.instance_count = entries.size()

	for i in entries.size():
		var e := entries[i]
		var pos := _grid_data.grid_to_surface_world(e["coord"]) + Vector3(0.0, e["lift"], 0.0)
		var s: float = e["scale"]
		var basis := Basis.IDENTITY.scaled(Vector3(s, 1.0, s))
		mm.set_instance_transform(i, Transform3D(basis, pos))
		mm.set_instance_color(i, e["color"])

	_highlights_mmi.multimesh = mm


func _rebuild_boundary() -> void:
	if _grid_data == null:
		return

	var gs := _grid_data.grid_size
	var cs := _grid_data.cell_size
	var total_size := Vector3(gs.x * cs.x, gs.y * cs.y, gs.z * cs.z)
	var center := _grid_data.origin_offset + Vector3(
		(gs.x - 1) * cs.x * 0.5,
		(gs.y - 1) * cs.y * 0.5,
		(gs.z - 1) * cs.z * 0.5
	)

	var box := BoxMesh.new()
	box.size = total_size
	var vol_mat := StandardMaterial3D.new()
	vol_mat.albedo_color = Color(0.2, 0.55, 1.0, 0.08)
	vol_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vol_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vol_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	vol_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	box.material = vol_mat

	_boundary_mesh.mesh = box
	_boundary_mesh.position = center

	var half := total_size * 0.5
	var corners := [
		Vector3(-half.x, -half.y, -half.z),
		Vector3(half.x, -half.y, -half.z),
		Vector3(half.x, -half.y, half.z),
		Vector3(-half.x, -half.y, half.z),
		Vector3(-half.x, half.y, -half.z),
		Vector3(half.x, half.y, -half.z),
		Vector3(half.x, half.y, half.z),
		Vector3(-half.x, half.y, half.z),
	]
	var edge_indices := [
		0, 1, 1, 2, 2, 3, 3, 0,
		4, 5, 5, 6, 6, 7, 7, 4,
		0, 4, 1, 5, 2, 6, 3, 7,
	]

	var line_mesh := ImmediateMesh.new()
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.35, 0.75, 1.0, 0.55)
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mesh.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
	for idx: int in edge_indices:
		line_mesh.surface_add_vertex(corners[idx])
	line_mesh.surface_end()

	_boundary_outline.mesh = line_mesh
	_boundary_outline.position = center
