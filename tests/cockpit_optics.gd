extends SceneTree
# Exercise the normal key, camera and material paths. Pixel output from the
# downward SubViewport is checked separately by the offscreen renderer.
const Game=preload("res://game.gd")
const Lens=preload("res://collimator.gdshader")
const KEYS:=[KEY_1,KEY_2,KEY_3,KEY_4]
const ZEROES:=[420.0,30.0,35.0,0.0]
const STEP:=[40.0,5.0,5.0,1.25]
var g
var opt
var side:=""
var tests:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	tests+=1
	if not ok:
		failed+=1
		print("FAIL ",side," ",label)

func press(key:Key):
	var ev:=InputEventKey.new()
	ev.keycode=key
	ev.pressed=true
	g.sim_only=false
	g._input(ev)
	g.sim_only=true
	g.look(0)

func fly(height:float,speed:float):
	var f=g.f
	f.state="air"
	f.p=Vector3(250,height,-900)
	f.speed=speed
	f.pitch=0
	f.bank=0
	f.heading=0
	f.flaps=0
	f.flap_cmd=0
	f.vel=f.forward()*speed
	f.attitude()
	g.frames+=1
	g.sync_model()
	g.look(0)

func run():
	g=Game.new()
	g.headless=true
	g.sim_only=true
	root.add_child(g)
	opt=g.cockpit.sight
	for jp in [false,true]:
		g.japanese=jp
		side="JP" if jp else "US"
		g.restart(false)
		fly(170,88)
		var ammo:Dictionary=g.f.ammo.duplicate()
		press(KEY_V)
		check(g.cockpit.visible and not g.aircraft.visible and opt.assist,"V opens aided cockpit")
		hardware()
		guns()
		rockets()
		bombs()
		torpedoes()
		check(ammo==g.f.ammo and g.war.shots.is_empty(),"aiming never fires or releases stores")
		views()
		await process_frame
	g.queue_free()
	await process_frame
	print("COCKPIT OPTICS ",tests-failed," / ",tests)
	quit(0 if failed==0 else 1)

func hardware():
	var glass:MeshInstance3D=opt.get_node("Combiner")
	var lens:MeshInstance3D=opt.eyepiece.get_node("Objective")
	var projector:MeshInstance3D=opt.geo.get_node("projector")
	check(glass.mesh.surface_get_material(0)==opt.reflector and opt.reflector.shader==Lens,
			"combiner uses optical shader")
	check(lens.mesh.surface_get_material(0)==opt.telescope and opt.telescope.shader==Lens and
			opt.telescope.get_shader_parameter("ocular")==true,"telescope has independent optical material")
	check(glass.get_aabb().size.z>0.02 and glass.get_aabb().size.x>0.1 and
			projector.get_aabb().size.z>0.05,"raked glass and solid projector")
	check(glass.layers==2 and lens.layers==2 and projector.layers==2 and
			(g.cam.cull_mask & 2)!=0,"instrument layer isolated from mirror")
	check(opt.drum.get_aabb().size.z>0.02 and opt.selector.get_aabb().size.z>0.02,
			"mechanical drum and selector have depth")
	check(glass.is_visible_in_tree() and not lens.is_visible_in_tree(),"front glass alone visible")

func channel(i:int):
	press(KEYS[i])
	var mat:ShaderMaterial=opt.telescope if opt.active_scope else opt.reflector
	check(opt.mode==i and mat.get_shader_parameter("mode")==i,"channel "+str(i))
	var plate:Vector3=Vector3.UP.rotated(Vector3.BACK,-i*PI/2)
	var labels:=true
	for k in 4:
		labels=labels and g.cockpit._names[k].visible==(k==i)
	check(plate.dot(opt.selector.basis.y)>0.999 and labels,"selector and engraving "+str(i))

func manual(i:int):
	press(KEY_Y)
	var mat:ShaderMaterial=opt.telescope if opt.active_scope else opt.reflector
	check(not opt.assist and not opt.has_mark and not opt.has_course and not opt.impact.is_finite(),
			"manual mode removes computed cue "+str(i))
	check(mat.get_shader_parameter("aided")==false and mat.get_shader_parameter("has_mark")==false and
			mat.get_shader_parameter("has_course")==false,"no assisted marks on active optic "+str(i))
	var rest:Basis=opt.drum.basis
	press(KEY_BRACKETRIGHT)
	check(opt.scale_value(i)==ZEROES[i]+STEP[i] and opt.drum.basis.y.dot(rest.y)<0.999,
			"forward detent changes reading and physical drum "+str(i))
	match i:
		0: check(mat.get_shader_parameter("span")<0.036,"longer gun range shrinks measuring ring")
		1: check(is_equal_approx(mat.get_shader_parameter("trim"),-0.035),"rocket depression in milliradians")
		2: check(is_equal_approx(opt.tilted,deg_to_rad(40)) and
				is_equal_approx(g.f.body.z.angle_to(opt.optical_basis.z),opt.tilted),"manual bomb mirror inclination")
		3: check(is_equal_approx(mat.get_shader_parameter("side_trim"),tan(deg_to_rad(STEP[3]))),
				"torpedo angle moves graticule sideways")
	press(KEY_BRACKETLEFT)
	check(opt.scale_value(i)==ZEROES[i] and opt.drum.basis.is_equal_approx(rest),"reverse detent "+str(i))
	press(KEY_Y)
	check(opt.assist and mat.get_shader_parameter("aided")==true,"restore assistance "+str(i))

func guns():
	var plane=g.new_enemy("fighter",g.cam.position-g.f.body.z*520,PI,1)
	g.selected=plane
	plane.pos=g.cam.position-g.f.body.z*520
	plane.vel=g.f.vel+Vector3.RIGHT*57
	var store:String=g.war.weapon
	channel(0)
	check(g.war.weapon==store and g.war.gun_dir().dot(-g.cam.basis.z)>0.9999,"gun axis independent of stores")
	check(opt.has_mark and opt.aim.x>0.04 and opt.reflector.get_shader_parameter("solution")==opt.aim,
			"lead follows right-moving aircraft")
	plane.vel=g.f.vel+Vector3.LEFT*57
	g.look(0)
	check(opt.has_mark and opt.aim.x< -0.04,"lead follows left-moving aircraft")
	manual(0)
	plane.pos-=g.f.body.z*1600
	g.look(0)
	check(not opt.has_mark,"distant aircraft does not retain previous lead")
	var housing:Vector3=opt.drum.global_position
	var eye:Vector3=g.cam.global_position
	press(g.keys.slot("zoom",0))
	check(g.zoom and g.cam.fov<40 and not opt.active_scope and eye.distance_to(g.cam.global_position)>0.03 and
			housing.distance_to(opt.drum.global_position)<0.001,"eye moves towards fixed reflector in zoom")
	press(g.keys.slot("zoom",0))

func rockets():
	g.selected=null
	fly(67,83)
	channel(1)
	check(g.war.weapon=="rocket" and opt.valid and opt.has_mark and opt.impact.is_finite(),
			"rocket solution replaces gun lead")
	manual(1)
	var rounds:int=g.f.ammo.rocket
	g.f.ammo.rocket=0
	g.look(0)
	check(not opt.valid and not opt.has_mark,"empty racks suppress rocket marker")
	g.f.ammo.rocket=rounds

func bombs():
	fly(360,83)
	g.selected=g.flagship
	channel(2)
	check(g.war.weapon=="bomb" and not opt.active_scope and is_equal_approx(opt.impact.y,g.flagship.height),
			"selected flight deck sets bomb reference plane")
	var deck:Vector3=opt.impact
	press(g.keys.slot("zoom",0))
	check(opt.active_scope and opt.eyepiece.is_visible_in_tree() and not opt.get_node("Combiner").visible,
			"C selects the downward bomb telescope")
	var ray:Vector3=(deck-g.cam.position).normalized()
	check(opt.tilted>0 and -opt.optical_basis.z.y<0 and (-opt.optical_basis.z).dot(ray)>0.999 and
			g.cam.basis.z.dot(g.f.body.z)>0.999,"downward optical axis independent of forward pilot camera")
	check(opt.has_mark and absf(opt.aim.y)<0.002 and opt.telescope.get_shader_parameter("solution")==opt.aim,
			"assisted elevation centers the fall angle")
	g.selected=null
	g.look(0)
	check(absf(opt.impact.y-0.1)<0.01 and opt.impact.z<deck.z,"sea-level solution replaces deck solution")
	manual(2)
	press(g.keys.slot("zoom",0))
	check(not opt.active_scope and not opt.eyepiece.visible and opt.get_node("Combiner").visible,
			"C returns to forward glass")

func torpedoes():
	fly(34,76)
	g.selected=g.flagship
	g.flagship.pos=Vector3(g.f.p.x,0,g.f.p.z-1180)
	g.flagship.vel=Vector3.RIGHT*2.7
	channel(3)
	check(g.war.weapon=="torpedo" and opt.valid and opt.has_course and opt.has_mark and
			opt.reflector.get_shader_parameter("valid")==true,"level torpedo run")
	var track:Vector2=opt.lead
	check(absf(track.x)<0.005 and opt.aim.x>track.x+0.03 and opt.entry.y<track.y and
			opt.reflector.get_shader_parameter("entry")==opt.entry,"entry, course and starboard ship lead")
	g.flagship.vel=Vector3.LEFT*2.7
	g.look(0)
	check(track.is_equal_approx(opt.lead) and opt.aim.x<track.x-0.03,"target reversal does not turn torpedo course")
	manual(3)
	g.flagship.vel=Vector3.ZERO
	g.flagship.pos.z=opt.impact.z-82
	g.look(0)
	check(not opt.valid,"short of arming distance")
	g.flagship.pos.z=g.f.p.z-1180
	fly(110,76)
	check(not opt.valid and opt.reflector.get_shader_parameter("valid")==false,"high release flagged")
	fly(34,130)
	check(not opt.valid,"overspeed flagged")
	fly(34,76)
	g.selected=g.home
	g.look(0)
	check(opt.aim.is_equal_approx(track) and opt.reflector.get_shader_parameter("course")==track,
			"own ship leaves straight course without target lead")

func views():
	channel(2)
	press(g.keys.slot("zoom",0))
	g.rear=true
	g.look(0)
	check(not g.cockpit.visible and not opt.active_scope and not opt.eyepiece.visible,"rear view closes telescope")
	g.rear=false
	g.look(0)
	check(opt.active_scope and g.cockpit.visible,"forward view restores telescope")
	press(KEY_V)
	check(not g.cockpit.visible and not opt.active_scope,"external view closes telescope")
	press(KEY_V)
	press(KEY_V)
	check(opt.active_scope,"return to cockpit restores bomb view")
	g.restart(false,true)
	check(not opt.active_scope and not opt.gun and not g.cockpit.visible and not g.zoom,"new scene stows optics")
