extends SceneTree
## No window, sound, profile writes or GPU prerequisite. Visual acceptance is
## a separate capture pass. This verifies live quality state and restoration.
const Game=preload("res://game.gd")
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",label)

func run():
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	var path:="user://graphics-test-%d-%d.cfg"%[OS.get_process_id(),Time.get_ticks_usec()]
	check(g._read_quality(path)==1 and g.quality_level()==1,"standard on first launch")
	var sun:DirectionalLight3D=g.sky._sun
	var weather:Environment=g.sky.weather
	check(ProjectSettings.has_setting("shader_globals/bw_high_detail"),"shared shader switch")
	g.set_quality(2,false)
	check(g.high_spec and not g.low_spec and g.quality_level()==2,"high selection")
	check(root.msaa_3d==Viewport.MSAA_4X and root.anisotropic_filtering_level==Viewport.ANISOTROPY_16X,"high sampling")
	check(g._save_quality(path)==OK and g._read_quality(path)==2,"high saved in independent profile")
	g.restart(false,false,"strike")
	var body:MeshInstance3D=g.aircraft.get_node("airframe")
	check(body.material_override.roughness_texture!=null and body.material_override.disable_receive_shadows,"local finish with stable shading")
	check(body.mesh.surface_get_material(0).roughness_texture==null,"wingman cache unchanged")
	check(g.quality_level()==2 and g.fx._high and g.fx._batches[0].mesh.material is ShaderMaterial,"new sortie retains smoke detail")
	check(sun.shadow_enabled and sun.directional_shadow_mode==DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,"four shadow cascades")
	check(is_equal_approx(sun.directional_shadow_max_distance,720.) and root.mesh_lod_threshold<1.0,"extended draw detail")
	check(is_equal_approx(sun.directional_shadow_max_distance*sun.directional_shadow_split_1,40.7),"fixed deck cascade")
	check(weather.tonemap_mode==Environment.TONE_MAPPER_FILMIC,"high lighting")
	var ships:int=g.ships.size()
	var airframe=g.f
	g.fx.step(.01,[],Vector3.ZERO)
	g.fx.earth_hit(Vector3(12,0,-7),4.0,false)
	check(g.fx._flash.visible and g.fx._flash.light_energy>0.0,"local blast illuminates")
	g.fx.step(.22,[],Vector3.ZERO)
	check(not g.fx._flash.visible and g.fx._particles.size()>0,"blast fades ahead of dust")
	g.fx.explode(Vector3(2000,2,2000),10.0)
	check(not g.fx._flash.visible,"far blast has no local light")
	for i in 24:g.sky.assess(.03)
	check(g.sky.economy and g.high_spec and root.mesh_lod_threshold>1.0,"sustained load sheds distant detail")
	for i in 350:g.sky.assess(.015)
	check(not g.sky.economy and root.mesh_lod_threshold<1.0,"headroom restores high detail")
	g.sky.landscape("berlin")
	check(weather.fog_mode==Environment.FOG_MODE_DEPTH and weather.fog_depth_end<3500.,"land and sky meet before the edge")
	g.pilot.toggle_quality()
	check(g.low_spec and g.quality_level()==0 and not sun.shadow_enabled and root.msaa_3d==Viewport.MSAA_DISABLED,"high to light")
	check(weather.fog_mode==Environment.FOG_MODE_EXPONENTIAL and not g.fx._high and g.fx._batches[0].mesh.material is StandardMaterial3D,"city palette and smoke fall back")
	g.pilot.toggle_quality()
	check(g.quality_level()==1 and root.msaa_3d==Viewport.MSAA_2X and root.anisotropic_filtering_level==Viewport.ANISOTROPY_4X,"light to standard")
	check(body.material_override.roughness_texture==null,"original paint restored")
	check(weather.tonemap_mode==Environment.TONE_MAPPER_LINEAR and is_equal_approx(sun.directional_shadow_max_distance,370.),"standard lighting restored")
	check(g.f==airframe and ships==g.ships.size(),"no sortie restart while changing graphics")
	g.set_quality(g._read_quality(path),false)
	check(g.high_spec and weather.fog_mode==Environment.FOG_MODE_DEPTH,"saved high preset restored without touching records")
	var invalid:=ConfigFile.new()
	invalid.set_value("graphics","quality","bad value")
	check(invalid.save(path)==OK and g._read_quality(path)==1,"invalid preset falls back to standard")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	g.queue_free()
	await process_frame
	print("QUALITY ",checks-failed," / ",checks)
	quit(int(failed>0))
