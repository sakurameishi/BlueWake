extends Node3D

# Reuse the same pre-integrated cloud lighting over the sky and water.
const SKY_SHADER = preload("res://sea_sky.gdshader")
const SEA_SHADER = preload("res://sea_water.gdshader")
const SUN = Vector3(-0.5510, 0.4793, -0.6829)

var weather: Environment
var ocean: MeshInstance3D
var sea_material: ShaderMaterial
var _sun:DirectionalLight3D
var _last_frame:=0
var _load:=0.0
var _recovery:=0.0
var economy:=false
var _level:=1
var _menu:=false
var _scene_id:=""

# Use wall time: physics can run several times for each displayed frame.
# Hysteresis keeps the graphics settings stable across isolated long frames.
func monitor(low:bool):
	var now:=Time.get_ticks_usec()
	var dt:=(now-_last_frame)*0.000001
	_last_frame=now
	if low:
		_budget(true)
		return
	if dt<=0.001 or dt>0.17:return
	assess(dt)

func assess(dt:float):
	if not economy:
		_load=clampf(_load+(dt if dt>0.021 else -0.55*dt),0.0,0.6)
		if _load>=0.32:_budget(true)
	else:
		_recovery=maxf(0.0,_recovery+(dt if dt<0.0178 else -3.0*dt))
		if _recovery>=5.0:_budget(false)

func reset_budget():
	_budget(false)
	_last_frame=0
	_load=0
	_recovery=0

func _budget(enable:bool):
	if economy==enable:return
	economy=enable
	_load=0
	_recovery=0
	_apply_budget()

func quality(level:int,menu:bool):
	_level=level
	_menu=menu
	economy=level==0
	var high:=level==2
	_sun.shadow_enabled=level>0
	if not menu:
		_sun.light_energy=(0.93 if _scene_id in ["berlin","seelow"] else 1.14) if high else 1.18
		_sun.light_color=Color("fff4e5" if high else "fff0da")
		_sun.shadow_bias=0.035 if high else 0.045
		_sun.shadow_normal_bias=1.15 if high else 1.45
	weather.ambient_light_energy=0.45 if high else 0.48
	weather.tonemap_mode=Environment.TONE_MAPPER_FILMIC if high else Environment.TONE_MAPPER_LINEAR
	weather.tonemap_white=2.15 if high else 1.0
	weather.tonemap_exposure=.94 if high else 1.0
	weather.sky.sky_material.set_shader_parameter("high_detail",high)
	_atmosphere()
	_apply_budget()

func _apply_budget():
	var high:=_level==2 and not economy
	# Retain the close deck/wing cascade at 40.7 m, even when the far
	# cascades fall back. Never resize the atlas on a frame-time spike.
	var reach:=94.0 if _menu else (155.0 if economy else (720.0 if high else 370.0))
	_sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if high else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance=reach
	_sun.directional_shadow_split_1=0.11 if _menu else 40.7/reach
	_sun.directional_shadow_split_2=0.29 if _menu else 0.195
	_sun.directional_shadow_split_3=0.58 if _menu else 0.46
	sea_material.set_shader_parameter("economy",economy)
	RenderingServer.global_shader_parameter_set("bw_high_detail",high)
	get_viewport().mesh_lod_threshold=2.35 if economy else (0.62 if high else 1.0)

func _map(path: String) -> ImageTexture:
	# These are deliberately delivered as ordinary PNGs so the playable
	# folder can be launched without first opening an editor.
	var image := Image.load_from_file(path)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func build() -> void:
	var sky_map := _map("res://sea_clouds.png")
	var cloud_material := ShaderMaterial.new()
	cloud_material.shader = SKY_SHADER
	cloud_material.set_shader_parameter("cloud_map", sky_map)
	cloud_material.set_shader_parameter("toward_sun", SUN.normalized())
	var sky := Sky.new()
	sky.sky_material = cloud_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY

	weather = Environment.new()
	weather.background_mode = Environment.BG_SKY
	weather.sky = sky
	weather.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	weather.ambient_light_color = Color("#b0c9e0")
	weather.ambient_light_energy = 0.48
	weather.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	weather.fog_enabled = true
	weather.fog_light_color = Color("#bed0da")
	weather.fog_light_energy = 1.0
	weather.fog_density = 0.000056
	weather.fog_sun_scatter = 0.05
	weather.fog_sky_affect = 0.0
	var sky_node := WorldEnvironment.new()
	sky_node.environment = weather
	add_child(sky_node)

	var sunlight := DirectionalLight3D.new()
	_sun=sunlight
	sunlight.name = "Trade wind sun"
	sunlight.light_color = Color("#fff0da")
	sunlight.light_energy = 1.18
	sunlight.shadow_enabled = true
	sunlight.shadow_bias = 0.045
	sunlight.shadow_normal_bias = 1.45
	sunlight.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# Fit the near cascade to the aircraft and its deck shadow even in
	# the wide chase view, without raising the shadow atlas resolution.
	sunlight.directional_shadow_split_1 = 0.11
	sunlight.directional_shadow_blend_splits = true
	sunlight.directional_shadow_max_distance = 370.0
	sunlight.transform.basis = Basis.looking_at(-SUN.normalized(), Vector3.UP)
	add_child(sunlight)

	sea_material = ShaderMaterial.new()
	sea_material.shader = SEA_SHADER
	sea_material.set_shader_parameter("toward_sun", SUN.normalized())
	sea_material.set_shader_parameter("cloud_map", sky_map)
	sea_material.set_shader_parameter("swell", _map("res://sea_swell.png"))
	ocean = MeshInstance3D.new()
	ocean.name = "Sea"
	ocean.mesh = _radial_grid()
	ocean.material_override = sea_material
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ocean.extra_cull_margin = 2.0
	add_child(ocean)
	_islands()

func landscape(id:String):
	_scene_id=id
	var east:=id in ["seelow","berlin"]
	ocean.visible=not east
	get_node("Outlying islands").visible=not east
	_atmosphere()

func _atmosphere():
	var id:=_scene_id
	var east:=id in ["seelow","berlin"]
	weather.fog_mode=Environment.FOG_MODE_EXPONENTIAL
	weather.fog_sun_scatter=0.05
	weather.sky.sky_material.set_shader_parameter("inland",east and _level==2)
	weather.fog_density=(0.00115 if id=="berlin" else 0.00060) if east else 0.000056
	weather.fog_light_color=Color("bcb8aa" if east else "bed0da")
	weather.fog_sky_affect=0.35 if east else 0.0
	weather.ambient_light_color=Color("d7d4cf" if east else "b0c9e0")
	if _level==2:
		weather.ambient_light_color=Color("bac9dc" if east else "b3d1ee")
		if east:
			# Exponential fog bleached the city at tactical flight height
			# but still exposed the edge of the finite terrain. Match the
			# final depth band to the sky before the last ground tiles.
			weather.fog_mode=Environment.FOG_MODE_DEPTH
			weather.fog_depth_begin=36.
			weather.fog_depth_end=3100. if id=="berlin" else 3650.
			weather.fog_depth_curve=.76
			weather.fog_density=1.
			weather.fog_sky_affect=.14
			weather.fog_sun_scatter=0.
			weather.fog_light_color=Color("99a5b0" if id=="berlin" else "a2afba")
			weather.sky.sky_material.set_shader_parameter("horizon",weather.fog_light_color)
		else:
			weather.fog_density*=.84

func tick(t: float, camera_pos: Vector3) -> void:
	if not ocean.visible:return
	# Sampling the waves in world space keeps them attached to the sea as
	# the high-resolution centre of the mesh follows the camera.
	ocean.position = Vector3(camera_pos.x, 0.0, camera_pos.z)
	sea_material.set_shader_parameter("elapsed", t)
	sea_material.set_shader_parameter("simulation_eye", camera_pos)

func _radial_grid() -> ArrayMesh:
	const STEPS := 150
	const SECTORS := 176
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var rays := PackedVector3Array()
	for i in SECTORS:
		var theta := TAU * i / SECTORS
		rays.append(Vector3(cos(theta), 0.0, sin(theta)))
	for ring in range(STEPS + 1):
		var radius := 5.0 * (exp(log(6441.0) * ring / STEPS) - 1.0)
		for i in SECTORS:
			verts.append(rays[i] * radius)
			normals.append(Vector3.UP)
			if ring == 0:
				continue
			var outer := ring * SECTORS + i
			var next := ring * SECTORS + (i + 1) % SECTORS
			indices.append(outer - SECTORS)
			indices.append(outer)
			indices.append(next)
			indices.append(outer - SECTORS)
			indices.append(next)
			indices.append(next - SECTORS)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _islands() -> void:
	# Distant volcanic ridges stay well outside the fleet's operating box.
	# Each record gives the centre, X and Z radii, and summit elevation.
	var chain := [
		[-15100, -12300, 2850, 5940, 1340],
		[-13600, -5100, 2100, 4910, 820],
		[-13100, 2000, 1520, 2690, 610],
		[-14900, 5350, 1280, 1850, 480],
		[13400, -16800, 1850, 4470, 700],
		[14600, -7900, 3100, 6210, 1280],
		[12800, -750, 1420, 2400, 390],
		[16200, 7100, 3300, 4830, 880]
	]
	var relief := FastNoiseLite.new()
	relief.seed = 1945
	relief.frequency = 0.00052
	relief.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	relief.fractal_octaves = 5
	var stone := StandardMaterial3D.new()
	stone.vertex_color_use_as_albedo = true
	stone.roughness = 1.0
	stone.cull_mode = BaseMaterial3D.CULL_DISABLED
	var grid := SurfaceTool.new()
	grid.begin(Mesh.PRIMITIVE_TRIANGLES)
	grid.set_material(stone)
	const W := 33
	const D := 49
	for k in chain.size():
		var island: Array = chain[k]
		for j in D:
			var v := 2.0 * j / (D - 1) - 1.0
			for i in W:
				var u := 2.0 * i / (W - 1) - 1.0
				var x: float = island[0] + island[2] * u
				var z: float = island[1] + island[3] * v
				var rock := relief.get_noise_2d(x, z)
				var profile := maxf(0.0, 1.0 - u*u - v*v)
				var h: float = island[4] * profile * (0.74 + rock * 0.51) - 95.0
				grid.set_color(Color("#263d3b").lerp(Color("#667066"), clampf(h / 1350.0, 0.0, 1.0)))
				grid.add_vertex(Vector3(x, h, z))
				if i == 0 or j == 0:
					continue
				var index := k * W * D + j * W + i
				grid.add_index(index - W - 1)
				grid.add_index(index - W)
				grid.add_index(index - 1)
				grid.add_index(index - 1)
				grid.add_index(index - W)
				grid.add_index(index)
	grid.generate_normals()
	var shore := MeshInstance3D.new()
	shore.name = "Outlying islands"
	shore.mesh = grid.commit()
	shore.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shore)
