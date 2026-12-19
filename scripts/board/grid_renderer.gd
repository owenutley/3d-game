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

const TILE_CUTOUT_SHADER := """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform bool u_cutout_enabled = false;
uniform vec3 u_char_pos = vec3(0.0);
uniform float u_char_feet_y = 0.0;
uniform vec3 u_ray_origin = vec3(0.0);
uniform vec3 u_ray_dir = vec3(0.0, 0.0, -1.0);
uniform float u_char_depth = 10.0;
uniform float u_cutout_radius = 2.2;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.85;

	if (u_cutout_enabled) {
		vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		if (world_pos.y > u_char_feet_y + 0.05) {
			float pixel_depth = dot(world_pos - u_ray_origin, u_ray_dir);
			if (pixel_depth > 0.2 && pixel_depth < u_char_depth - 0.55) {
				vec3 to_px = world_pos - u_char_pos;
				float along = dot(to_px, u_ray_dir);
				float perp_dist = length(to_px - u_ray_dir * along);
				if (perp_dist < u_cutout_radius) {
					discard;
				}
			}
		}
	}
}
"""

const CUTOUT_CAP_SHADER := """
shader_type spatial;
render_mode cull_front, depth_draw_opaque;

uniform sampler3D u_occupancy_tex : filter_nearest, repeat_disable;
uniform vec3 u_grid_min = vec3(0.0);
uniform vec3 u_grid_extent = vec3(1.0);
uniform vec3 u_cell_size = vec3(2.0);
uniform vec3 u_char_pos = vec3(0.0);
uniform float u_char_feet_y = 0.0;
uniform vec3 u_ray_dir = vec3(0.0, 0.0, -1.0);
uniform vec3 u_interior_color : source_color = vec3(0.18, 0.20, 0.23);

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (world_pos.y <= u_char_feet_y + 0.05) {
		discard;
	}

	vec3 uvw = (world_pos - u_grid_min) / u_grid_extent;
	if (any(lessThan(uvw, vec3(0.0))) || any(greaterThanEqual(uvw, vec3(1.0)))) {
		discard;
	}

	float occ = texture(u_occupancy_tex, uvw).r;
	if (occ < 0.5) {
		discard;
	}

	// Orient normal inward toward the sightline so directional & ambient light shade the cut wall
	vec3 to_px = world_pos - u_char_pos;
	vec3 radial = normalize(to_px - u_ray_dir * dot(to_px, u_ray_dir));
	NORMAL = (VIEW_MATRIX * vec4(-radial, 0.0)).xyz;

	// Subtle procedural stone/strata + cell-seam pattern for solid interior readability
	vec3 cell_pos = (world_pos - u_grid_min) / u_cell_size;
	vec3 cell_fract = fract(cell_pos);
	float seam = step(0.95, max(cell_fract.x, max(cell_fract.y, cell_fract.z)))
		+ step(0.95, max(1.0 - cell_fract.x, max(1.0 - cell_fract.y, 1.0 - cell_fract.z)));
	float grain = hash31(floor(world_pos * 4.5)) * 0.06 - 0.03;
	float strata = sin(world_pos.y * 5.0) * 0.02;

	vec3 col = u_interior_color + vec3(grain + strata);
	col = mix(col, col * 0.72, clamp(seam, 0.0, 1.0) * 0.45);
	ALBEDO = col;
	ROUGHNESS = 0.92;
}
"""

const FLOOR_CAP_SHADER := """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler3D u_occupancy_tex : filter_nearest, repeat_disable;
uniform vec3 u_grid_min = vec3(0.0);
uniform vec3 u_grid_extent = vec3(1.0);
uniform vec3 u_cell_size = vec3(2.0);
uniform vec3 u_char_pos = vec3(0.0);
uniform vec3 u_ray_origin = vec3(0.0);
uniform vec3 u_ray_dir = vec3(0.0, 0.0, -1.0);
uniform float u_char_depth = 10.0;
uniform float u_cutout_radius = 2.2;
uniform vec3 u_interior_color : source_color = vec3(0.24, 0.27, 0.30);

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float pixel_depth = dot(world_pos - u_ray_origin, u_ray_dir);
	if (pixel_depth <= 0.2 || pixel_depth >= u_char_depth - 0.55) {
		discard;
	}

	vec3 to_px = world_pos - u_char_pos;
	float along = dot(to_px, u_ray_dir);
	float perp_dist = length(to_px - u_ray_dir * along);
	if (perp_dist >= u_cutout_radius) {
		discard;
	}

	vec3 uvw = (world_pos - u_grid_min) / u_grid_extent;
	if (any(lessThan(uvw, vec3(0.0))) || any(greaterThanEqual(uvw, vec3(1.0)))) {
		discard;
	}

	float occ = texture(u_occupancy_tex, uvw).r;
	if (occ < 0.5) {
		discard;
	}

	vec3 cell_pos = (world_pos - u_grid_min) / u_cell_size;
	vec3 cell_fract = fract(cell_pos);
	float seam = step(0.95, max(cell_fract.x, max(cell_fract.y, cell_fract.z)))
		+ step(0.95, max(1.0 - cell_fract.x, max(1.0 - cell_fract.y, 1.0 - cell_fract.z)));
	float grain = hash31(floor(world_pos * 4.5)) * 0.06 - 0.03;

	vec3 col = u_interior_color + vec3(grain);
	col = mix(col, col * 0.72, clamp(seam, 0.0, 1.0) * 0.45);
	ALBEDO = col;
	ROUGHNESS = 0.92;
}
"""

const NEARBY_HIGHLIGHT_SHADER := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back;

uniform vec3 u_char_pos = vec3(0.0);
uniform bool u_is_ortho = false;

void fragment() {
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// Never draw the highlight on top of the character's body/head
	vec3 rd = u_is_ortho
		? normalize((INV_VIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz)
		: normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 ro = u_is_ortho ? (world_pos - rd * 50.0) : CAMERA_POSITION_WORLD;
	float rd_xz_len2 = dot(rd.xz, rd.xz);
	if (rd_xz_len2 > 1e-5) {
		float t_xz = dot(u_char_pos.xz - ro.xz, rd.xz) / rd_xz_len2;
		float t_floor = length(world_pos - ro);
		if (t_xz > 0.0 && t_xz < t_floor - 0.05) {
			vec3 p_at_char = ro + rd * t_xz;
			float min_y = u_char_pos.y - 0.82;
			float max_y = u_char_pos.y + 0.68;
			float clamped_y = clamp(p_at_char.y, min_y, max_y);
			float d = length(p_at_char - vec3(u_char_pos.x, clamped_y, u_char_pos.z));
			if (d < 0.40) {
				discard;
			}
		}
	}

	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
"""

const TILE_FACE_DEFS: Array[Dictionary] = [
	{"dir": Vector3i(0, 1, 0), "n": Vector3(0, 1, 0), "u": Vector3(1, 0, 0), "v": Vector3(0, 0, 1), "ui": Vector3i(1, 0, 0), "vi": Vector3i(0, 0, 1)},
	{"dir": Vector3i(0, -1, 0), "n": Vector3(0, -1, 0), "u": Vector3(1, 0, 0), "v": Vector3(0, 0, -1), "ui": Vector3i(1, 0, 0), "vi": Vector3i(0, 0, -1)},
	{"dir": Vector3i(1, 0, 0), "n": Vector3(1, 0, 0), "u": Vector3(0, 0, 1), "v": Vector3(0, 1, 0), "ui": Vector3i(0, 0, 1), "vi": Vector3i(0, 1, 0)},
	{"dir": Vector3i(-1, 0, 0), "n": Vector3(-1, 0, 0), "u": Vector3(0, 0, -1), "v": Vector3(0, 1, 0), "ui": Vector3i(0, 0, -1), "vi": Vector3i(0, 1, 0)},
	{"dir": Vector3i(0, 0, 1), "n": Vector3(0, 0, 1), "u": Vector3(1, 0, 0), "v": Vector3(0, -1, 0), "ui": Vector3i(1, 0, 0), "vi": Vector3i(0, -1, 0)},
	{"dir": Vector3i(0, 0, -1), "n": Vector3(0, 0, -1), "u": Vector3(1, 0, 0), "v": Vector3(0, 1, 0), "ui": Vector3i(1, 0, 0), "vi": Vector3i(0, 1, 0)},
]

const CUTOUT_RADIUS := 3.6
const EDGE_OUTLINE_COLOR := Color(0.22, 0.26, 0.32)

@export var tile_gap: float = 0.0
@export var collision_layer: int = 1

var _grid_data: GridData
var _tiles_mesh_inst: MeshInstance3D
var _edge_outline_inst: MeshInstance3D
var _shadow_caster_inst: MeshInstance3D
var _cutout_cap_inst: MeshInstance3D
var _floor_cap_inst: MeshInstance3D
var _nearby_mesh_inst: MeshInstance3D
var _highlights_mmi: MultiMeshInstance3D
var _boundary_mesh: MeshInstance3D
var _boundary_outline: MeshInstance3D
var _collider_body: StaticBody3D
var _tile_shader_mat: ShaderMaterial
var _cap_shader_mat: ShaderMaterial
var _floor_cap_shader_mat: ShaderMaterial
var _nearby_shader_mat: ShaderMaterial
var _occupancy_tex: ImageTexture3D
var _shadow_mat: StandardMaterial3D

# Maps PhysicsServer / StaticBody3D shape owner_id -> Vector3i
var _owner_to_coord: Dictionary = {}

# Current highlight state
var _hovered_coord: Variant = null
var _selected_coord: Variant = null
var _nearby_colors: Dictionary = {}
var _move_range: Array[Vector3i] = []
var _attack_range: Array[Vector3i] = []
var _path_coords: Array[Vector3i] = []


func _ready() -> void:
	_setup_nodes()


func _setup_nodes() -> void:
	if _tiles_mesh_inst == null:
		_tiles_mesh_inst = MeshInstance3D.new()
		_tiles_mesh_inst.name = "MergedTilesMesh"
		_tiles_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_tiles_mesh_inst)

	if _edge_outline_inst == null:
		_edge_outline_inst = MeshInstance3D.new()
		_edge_outline_inst.name = "MergedTilesEdgeOutline"
		_edge_outline_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var edge_mat := StandardMaterial3D.new()
		edge_mat.albedo_color = EDGE_OUTLINE_COLOR
		edge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_edge_outline_inst.material_override = edge_mat
		add_child(_edge_outline_inst)

	if _shadow_caster_inst == null:
		_shadow_caster_inst = MeshInstance3D.new()
		_shadow_caster_inst.name = "MergedTilesShadowCaster"
		_shadow_caster_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_shadow_mat = StandardMaterial3D.new()
		_shadow_caster_inst.material_override = _shadow_mat
		add_child(_shadow_caster_inst)

	if _cutout_cap_inst == null:
		_cutout_cap_inst = MeshInstance3D.new()
		_cutout_cap_inst.name = "CutoutCapMesh"
		_cutout_cap_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cutout_cap_inst.ignore_occlusion_culling = true
		_cutout_cap_inst.extra_cull_margin = 32.0
		_cutout_cap_inst.visible = false
		var cyl := CylinderMesh.new()
		cyl.top_radius = CUTOUT_RADIUS
		cyl.bottom_radius = CUTOUT_RADIUS
		cyl.height = 1.0
		cyl.radial_segments = 48
		cyl.rings = 1
		cyl.cap_top = true
		cyl.cap_bottom = false
		_cutout_cap_inst.mesh = cyl
		var cap_shader := Shader.new()
		cap_shader.code = CUTOUT_CAP_SHADER
		_cap_shader_mat = ShaderMaterial.new()
		_cap_shader_mat.shader = cap_shader
		_cutout_cap_inst.material_override = _cap_shader_mat
		add_child(_cutout_cap_inst)

	if _floor_cap_inst == null:
		_floor_cap_inst = MeshInstance3D.new()
		_floor_cap_inst.name = "CutoutFloorCapMesh"
		_floor_cap_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_floor_cap_inst.ignore_occlusion_culling = true
		_floor_cap_inst.extra_cull_margin = 32.0
		_floor_cap_inst.visible = false
		var plane := PlaneMesh.new()
		plane.size = Vector2(128.0, 128.0)
		_floor_cap_inst.mesh = plane
		var floor_shader := Shader.new()
		floor_shader.code = FLOOR_CAP_SHADER
		_floor_cap_shader_mat = ShaderMaterial.new()
		_floor_cap_shader_mat.shader = floor_shader
		_floor_cap_inst.material_override = _floor_cap_shader_mat
		add_child(_floor_cap_inst)

	if _highlights_mmi == null:
		_highlights_mmi = MultiMeshInstance3D.new()
		_highlights_mmi.name = "HighlightsMultiMesh"
		add_child(_highlights_mmi)

	if _nearby_mesh_inst == null:
		_nearby_mesh_inst = MeshInstance3D.new()
		_nearby_mesh_inst.name = "NearbyWalkableMesh"
		_nearby_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var nearby_shader := Shader.new()
		nearby_shader.code = NEARBY_HIGHLIGHT_SHADER
		_nearby_shader_mat = ShaderMaterial.new()
		_nearby_shader_mat.shader = nearby_shader
		_nearby_mesh_inst.material_override = _nearby_shader_mat
		add_child(_nearby_mesh_inst)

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


func set_nearby_walkable(coords_to_colors: Dictionary) -> void:
	_nearby_colors = coords_to_colors
	_rebuild_nearby_mesh()


func _rebuild_nearby_mesh() -> void:
	if _nearby_mesh_inst == null:
		return
	if _grid_data == null or _nearby_colors.is_empty():
		_nearby_mesh_inst.mesh = null
		return

	var hx := _grid_data.cell_size.x * 0.5
	var hz := _grid_data.cell_size.z * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for coord: Vector3i in _nearby_colors.keys():
		if not _grid_data.has_tile(coord):
			continue
		var col: Color = _nearby_colors[coord]
		var center := _grid_data.grid_to_surface_world(coord) + Vector3(0.0, 0.018, 0.0)
		var c0 := center + Vector3(-hx, 0.0, -hz)
		var c1 := center + Vector3(hx, 0.0, -hz)
		var c2 := center + Vector3(hx, 0.0, hz)
		var c3 := center + Vector3(-hx, 0.0, hz)

		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(c0)
		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(c1)
		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(c2)

		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(c0)
		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(c2)
		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(c3)

	_nearby_mesh_inst.mesh = st.commit()


func set_nearby_char_pos(char_pos: Vector3, is_ortho: bool = false) -> void:
	if _nearby_shader_mat != null:
		_nearby_shader_mat.set_shader_parameter("u_char_pos", char_pos)
		_nearby_shader_mat.set_shader_parameter("u_is_ortho", is_ortho)


func set_move_range(coords: Array[Vector3i]) -> void:
	_move_range = coords
	_refresh_highlights()


func set_attack_range(coords: Array[Vector3i]) -> void:
	_attack_range = coords
	_refresh_highlights()


func set_path(coords: Array[Vector3i]) -> void:
	_path_coords = coords
	_refresh_highlights()


func update_character_cutout(
	enabled: bool,
	char_pos: Vector3 = Vector3.ZERO,
	char_feet_y: float = 0.0,
	cam_pos: Vector3 = Vector3.ZERO,
	view_dir: Vector3 = Vector3.FORWARD,
	is_ortho: bool = false,
	cutout_radius: float = CUTOUT_RADIUS
) -> void:
	if _tile_shader_mat == null:
		return
	var active := enabled and cutout_radius > 0.02
	_tile_shader_mat.set_shader_parameter("u_cutout_enabled", active)
	if _cutout_cap_inst != null:
		_cutout_cap_inst.visible = active
	if _floor_cap_inst != null:
		_floor_cap_inst.visible = active
	if not active:
		return

	var ray_dir := view_dir.normalized() if is_ortho else (char_pos - cam_pos).normalized()
	var char_depth := (char_pos - cam_pos).dot(ray_dir)
	var ray_origin := (char_pos - ray_dir * char_depth) if is_ortho else cam_pos

	_tile_shader_mat.set_shader_parameter("u_char_pos", char_pos)
	_tile_shader_mat.set_shader_parameter("u_char_feet_y", char_feet_y)
	_tile_shader_mat.set_shader_parameter("u_ray_origin", ray_origin)
	_tile_shader_mat.set_shader_parameter("u_ray_dir", ray_dir)
	_tile_shader_mat.set_shader_parameter("u_char_depth", char_depth)
	_tile_shader_mat.set_shader_parameter("u_cutout_radius", cutout_radius)

	if _cutout_cap_inst != null and _cap_shader_mat != null:
		var cyl_len := maxf(0.1, char_depth - 0.55)
		var cyl_center := ray_origin + ray_dir * (cyl_len * 0.5)
		var up_ref := Vector3.UP if absf(ray_dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		var x_axis := up_ref.cross(ray_dir).normalized()
		var z_axis := x_axis.cross(ray_dir).normalized()
		var r_scale := cutout_radius / CUTOUT_RADIUS
		var cyl_basis := Basis(x_axis * r_scale, ray_dir * cyl_len, z_axis * r_scale)
		_cutout_cap_inst.global_transform = Transform3D(cyl_basis, cyl_center)
		_cap_shader_mat.set_shader_parameter("u_char_pos", char_pos)
		_cap_shader_mat.set_shader_parameter("u_char_feet_y", char_feet_y)
		_cap_shader_mat.set_shader_parameter("u_ray_dir", ray_dir)

	if _floor_cap_inst != null and _floor_cap_shader_mat != null:
		_floor_cap_inst.global_position = Vector3(char_pos.x, char_feet_y + 0.05, char_pos.z)
		_floor_cap_shader_mat.set_shader_parameter("u_char_pos", char_pos)
		_floor_cap_shader_mat.set_shader_parameter("u_ray_origin", ray_origin)
		_floor_cap_shader_mat.set_shader_parameter("u_ray_dir", ray_dir)
		_floor_cap_shader_mat.set_shader_parameter("u_char_depth", char_depth)
		_floor_cap_shader_mat.set_shader_parameter("u_cutout_radius", cutout_radius)


func clear_highlights() -> void:
	_hovered_coord = null
	_selected_coord = null
	_nearby_colors.clear()
	_move_range.clear()
	_attack_range.clear()
	_path_coords.clear()
	_rebuild_nearby_mesh()
	_refresh_highlights()


func _rebuild_tiles() -> void:
	if _tile_shader_mat == null:
		var shader := Shader.new()
		shader.code = TILE_CUTOUT_SHADER
		_tile_shader_mat = ShaderMaterial.new()
		_tile_shader_mat.shader = shader

	var tiles := _grid_data.get_all_tiles()
	if tiles.is_empty():
		_tiles_mesh_inst.mesh = null
		if _edge_outline_inst != null:
			_edge_outline_inst.mesh = null
		if _shadow_caster_inst != null:
			_shadow_caster_inst.mesh = null
		return

	var half := _grid_data.cell_size * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var edge_st := SurfaceTool.new()
	edge_st.begin(Mesh.PRIMITIVE_LINES)
	var seen_edges: Dictionary = {}

	for tile: GridTileData in tiles:
		var center := _grid_data.grid_to_world(tile.coord)
		var base_color: Color = TERRAIN_COLORS.get(tile.terrain_type, Color.GRAY)
		# Subtle checkerboard contrast for readability
		if (tile.coord.x + tile.coord.z) % 2 == 1:
			base_color = base_color.darkened(0.10)
		if tile.coord.y > 0:
			base_color = base_color.lightened(minf(0.25, tile.coord.y * 0.07))

		for face: Dictionary in TILE_FACE_DEFS:
			var dir: Vector3i = face["dir"]
			if _grid_data.has_tile(tile.coord + dir):
				continue

			var n: Vector3 = face["n"]
			var u: Vector3 = face["u"]
			var v: Vector3 = face["v"]
			var ui: Vector3i = face["ui"]
			var vi: Vector3i = face["vi"]
			var face_center := center + n * half
			var u_off := u * half
			var v_off := v * half

			var c0 := face_center - u_off - v_off
			var c1 := face_center + u_off - v_off
			var c2 := face_center + u_off + v_off
			var c3 := face_center - u_off + v_off

			st.set_normal(n)
			st.set_color(base_color)
			st.add_vertex(c0)
			st.set_normal(n)
			st.set_color(base_color)
			st.add_vertex(c1)
			st.set_normal(n)
			st.set_color(base_color)
			st.add_vertex(c2)

			st.set_normal(n)
			st.set_color(base_color)
			st.add_vertex(c0)
			st.set_normal(n)
			st.set_color(base_color)
			st.add_vertex(c2)
			st.set_normal(n)
			st.set_color(base_color)
			st.add_vertex(c3)

			var face_edges := [
				[c0, c1, -vi],
				[c1, c2, ui],
				[c2, c3, vi],
				[c3, c0, -ui],
			]
			for e: Array in face_edges:
				var e_dir: Vector3i = e[2]
				if not _grid_data.has_tile(tile.coord + e_dir) or _grid_data.has_tile(tile.coord + e_dir + dir):
					var p0: Vector3 = e[0]
					var p1: Vector3 = e[1]
					var mid_key := ((p0 + p1) * 50.0).round()
					if not seen_edges.has(mid_key):
						seen_edges[mid_key] = true
						edge_st.add_vertex(p0)
						edge_st.add_vertex(p1)

	var merged_mesh := st.commit()
	_tiles_mesh_inst.mesh = merged_mesh
	_tiles_mesh_inst.material_override = _tile_shader_mat
	if _edge_outline_inst != null:
		_edge_outline_inst.mesh = edge_st.commit()
	if _shadow_caster_inst != null:
		_shadow_caster_inst.mesh = merged_mesh
	_rebuild_occupancy_texture()


func _rebuild_occupancy_texture() -> void:
	if _grid_data == null or _cap_shader_mat == null:
		return
	var gs := _grid_data.grid_size
	var cs := _grid_data.cell_size
	var images: Array[Image] = []
	images.resize(gs.z)
	for z in gs.z:
		var img := Image.create(gs.x, gs.y, false, Image.FORMAT_R8)
		for y in gs.y:
			for x in gs.x:
				if _grid_data.has_tile(Vector3i(x, y, z)):
					img.set_pixel(x, y, Color(1.0, 0.0, 0.0, 1.0))
		images[z] = img

	_occupancy_tex = ImageTexture3D.new()
	_occupancy_tex.create(Image.FORMAT_R8, gs.x, gs.y, gs.z, false, images)

	var grid_min := _grid_data.origin_offset - cs * 0.5
	var grid_extent := Vector3(gs.x * cs.x, gs.y * cs.y, gs.z * cs.z)
	_cap_shader_mat.set_shader_parameter("u_occupancy_tex", _occupancy_tex)
	_cap_shader_mat.set_shader_parameter("u_grid_min", grid_min)
	_cap_shader_mat.set_shader_parameter("u_grid_extent", grid_extent)
	_cap_shader_mat.set_shader_parameter("u_cell_size", cs)
	if _floor_cap_shader_mat != null:
		_floor_cap_shader_mat.set_shader_parameter("u_occupancy_tex", _occupancy_tex)
		_floor_cap_shader_mat.set_shader_parameter("u_grid_min", grid_min)
		_floor_cap_shader_mat.set_shader_parameter("u_grid_extent", grid_extent)
		_floor_cap_shader_mat.set_shader_parameter("u_cell_size", cs)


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
	vol_mat.albedo_color = Color(0.2, 0.55, 1.0, 0.02)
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
	line_mat.albedo_color = Color(0.35, 0.75, 1.0, 0.18)
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mesh.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
	for idx: int in edge_indices:
		line_mesh.surface_add_vertex(corners[idx])
	line_mesh.surface_end()

	_boundary_outline.mesh = line_mesh
	_boundary_outline.position = center
