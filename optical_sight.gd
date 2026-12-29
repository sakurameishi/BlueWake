extends Node3D
# A physical reflector on the coaming, plus a retractable mirror for the
# downward bomb telescope. All flight cues use this game's own simulation.
const Frame=preload("res://airframes.gd")
const Lens=preload("res://collimator.gdshader")
const CASE:=Color("202b2c")
const DARK:=Color("0e151a")
const STEEL:=Color("63716d")
const EDGE:=Color("9b9f8f")
const BRASS:=Color("b78b49")
const PAINT:=Color("eadab7")
const RUBBER:=Color("232024")
const LENS:=Color("386d74")
const MODES:=["gun","rocket","bomb","torpedo"]
const TITLES:=["机炮","火箭","航弹","鱼雷"]
const SCOPE_FOV:=36.0
const GLASS_Z:=-0.644
const RADIUS:=0.109
var geo=Frame.new()
var reflector:=ShaderMaterial.new()
var telescope:=ShaderMaterial.new()
var scope:SubViewport
var downward:Camera3D
var eyepiece:Node3D
var knobs:=[0,0,0,0]
var drum:Node3D
var selector:Node3D
var assist:=true
var gun:=false
var mode:=1
var tilted:=0.0
var active_scope:=false
var valid:=true
var aim:=Vector2.ZERO
var lead:=Vector2.ZERO
var entry:=Vector2.ZERO
var has_mark:=false
var has_course:=false
var impact:=Vector3.INF
var optical_basis:=Basis.IDENTITY
var last_frame:=-1
var _point:=Vector3.INF
var _cached_velocity:=Vector3.ZERO
var _cached_basis:=Basis.IDENTITY
var _key:=[]
var _cached_hit:=Vector3.INF
var _lamp:=Color("ffb237")

func build():
	geo._type="optics_"
	add_child(geo)
	reflector.shader=Lens
	telescope.shader=Lens
	telescope.set_shader_parameter("ocular",true)
	telescope.set_shader_parameter("zoom_scale",tan(deg_to_rad(SCOPE_FOV/2)))
	eyepiece=Node3D.new()
	eyepiece.name="Bomb telescope"
	add_child(eyepiece)
	eyepiece.visible=false
	if not geo._cached("projector"):
		_mount()
	_fixed("projector")
	if not geo._cached("deflection"):
		_wheel(0.029,true)
	drum=_fixed("deflection")
	drum.position=Vector3(0.119,-0.096,-0.575)
	if not geo._cached("cam_plate"):
		_wheel(0.028,false)
	selector=_fixed("cam_plate")
	selector.position=Vector3(-0.119,-0.096,-0.575)
	if not geo._cached("bezel"):
		_bezel()
	var rim:=_fixed("bezel")
	rim.reparent(eyepiece,false)
	_aperture(false)
	_aperture(true)

func _fixed(id:String)->MeshInstance3D:
	var mesh:MeshInstance3D=geo._part(id)
	mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.layers=2
	return mesh

func _mount():
	# Feet are embedded in the fixed glare shield.
	geo._box(Vector3(0,-0.136,-0.663),Vector3(0.258,0.038,0.123),CASE)
	geo._box(Vector3(0,-0.109,-0.646),Vector3(0.184,0.063,0.099),DARK)
	for i in 4:
		var y:float=-0.102+i*0.0065
		geo._tube(Vector3(0,y,-0.645),Vector3(0,y+0.0067,-0.645),0.066-i*0.002,0.065-i*0.002,[CASE,STEEL,DARK,BRASS][i],32)
	geo._tube(Vector3(0,-0.079,-0.645),Vector3(0,-0.074,-0.645),0.054,0.046,LENS,32)
	geo._tube(Vector3(0,-0.074,-0.645),Vector3(0,-0.073,-0.645),0.042,0.036,Color("98c4ba"),28)
	for s:float in [-1,1]:
		var foot:=Vector3(0.105*s,-0.127,-0.644)
		var pin:=Vector3(0.108*s,-0.062,-0.621)
		geo._rod(foot,pin,0.011,CASE,10)
		geo._rod(foot+Vector3.BACK*0.034,pin,0.006,STEEL,8)
		geo._rod(pin,pin+Vector3.BACK*0.022,0.013,CASE,14)
		geo._rod(pin+Vector3.BACK*0.022,pin+Vector3.BACK*0.024,0.007,BRASS,8)
		geo._box(pin+Vector3.BACK*0.025,Vector3(0.009,0.0016,0.004),DARK)
		var top:=Vector3(0.108*s,0.058,-0.666)
		var corner:=Vector3(0.074*s,0.088,-0.677)
		geo._rod(pin,top,0.0039,CASE,8)
		geo._rod(top,corner,0.0038,CASE,8)
		geo._rod(pin+Vector3.UP*0.006,top,0.002,EDGE,6)
		geo._rod(foot,Vector3(0.119*s,-0.096,-0.569),0.017,DARK,16)
		# Engraved stops above the drum, pinned to the frame, not
		# the rotating dial. The pointer remains readable at full zoom.
		geo._box(Vector3(0.119*s,-0.071,-0.584),Vector3(0.028,0.013,0.032),CASE)
		geo._box(Vector3(0.119*s,-0.063,-0.571),Vector3(0.015,0.004,0.013),BRASS)
		geo._rod(pin+Vector3.BACK*0.024,pin+Vector3.BACK*0.026,0.0048,EDGE,8)
		geo._box(Vector3(s*0.119,-0.064,-0.567),Vector3(0.006,0.012,0.004),PAINT)
		for j in 3:
			var q:=Vector3((0.058+0.016*j)*s,-0.132,-0.596)
			geo._rod(q,q+Vector3.BACK*0.007,0.0038,STEEL,6)
	geo._rod(Vector3(-0.074,0.088,-0.677),Vector3(0.074,0.088,-0.677),0.0027,STEEL,8)
	geo._rod(Vector3(-0.108,-0.062,-0.621),Vector3(0.108,-0.062,-0.621),0.0023,STEEL,6)
	geo._box(Vector3(0,-0.105,-0.592),Vector3(0.125,0.028,0.019),CASE)
	geo._box(Vector3(0,-0.105,-0.581),Vector3(0.114,0.023,0.005),BRASS)
	geo._box(Vector3(0,-0.105,-0.578),Vector3(0.109,0.019,0.003),DARK)
	for s:float in [-1,1]:
		var stud:=Vector3(0.05*s,-0.105,-0.577)
		geo._rod(stud,stud+Vector3.BACK*0.004,0.0025,BRASS,8)
		geo._box(stud+Vector3.BACK*0.004,Vector3(0.0042,0.0007,0.0007),DARK)
		for j in 3:
			var pad:=Vector3(s*0.074,-0.095-j*0.009,-0.59)
			geo._box(pad,Vector3(0.024,0.004,0.016),STEEL)
			geo._box(pad+Vector3.BACK*0.009,Vector3(0.019,0.002,0.002),DARK)

func _wheel(r:float,fine:bool):
	var z:=Vector3.BACK
	geo._tube(-z*0.026,z*0.006,r,r,RUBBER,32)
	geo._tube(z*0.005,z*0.012,r,r*0.89,STEEL,32)
	geo._tube(z*0.012,z*0.016,r*0.89,r*0.81,CASE,32)
	geo._tube(z*0.016,z*0.019,r*0.32,r*0.29,BRASS,10)
	geo._rod(Vector3(-0.006,0,0.019),Vector3(0.006,0,0.019),0.001,DARK,4)
	for i in 32:
		var a:=Vector3.UP.rotated(z,i*TAU/32.0)
		geo._rod(a*r-z*0.01,a*r+z*0.005,0.0013,STEEL,4)
		var long:bool=i%(4 if fine else 8)==0
		geo._rod(a*r*(0.39 if long else 0.62)+z*0.016,a*r*0.81+z*0.016,0.0012 if long else 0.00055,PAINT if long else EDGE,4)
	if not fine: geo._rod(Vector3(0,0.010,0.017),Vector3(0,0.022,0.017),0.0022,Color("d9623b"),5)

func _bezel():
	var q:=Vector3(0,0,-0.504)
	for s:float in [-1,1]:
		geo._rod(Vector3(s*0.093,-0.137,-0.624),q+Vector3(s*0.086,-0.088,-0.008),0.014,CASE,10)
		var pin:=q+Vector3(s*0.118,0,-0.013)
		geo._rod(pin,pin+Vector3.RIGHT*s*0.031,0.019,STEEL,14)
		geo._rod(pin+Vector3.RIGHT*s*0.025,pin+Vector3.RIGHT*s*0.041,0.027,DARK,24)
		for j in 22:
			var groove:=pin+Vector3.UP.rotated(Vector3.RIGHT,TAU*j/22)*0.027
			geo._rod(groove+Vector3.RIGHT*s*0.026,groove+Vector3.RIGHT*s*0.04,0.0012,STEEL,4)
		geo._rod(pin+Vector3.RIGHT*s*0.04,pin+Vector3.RIGHT*s*0.043,0.025,BRASS,24)
	var profile:=[Vector2(0.111,-0.059),Vector2(0.130,-0.037),Vector2(0.130,-0.015),
		Vector2(0.133,-0.012),Vector2(0.133,-0.004),Vector2(0.129,0.003),Vector2(0.114,0.003),
		Vector2(0.112,0.001),Vector2(RADIUS,0),Vector2(RADIUS,-0.005)]
	for i in 64:
		var a:=Vector3.UP.rotated(Vector3.BACK,TAU*i/64)
		var b:=Vector3.UP.rotated(Vector3.BACK,TAU*(i+1)/64)
		for j in profile.size()-1:
			var p:Vector2=profile[j]
			var t:Vector2=profile[j+1]
			var x:=q+Vector3.BACK*p.y
			var y:=q+Vector3.BACK*t.y
			var normal:Vector3=(a+b).normalized()*(t.y-p.y)+Vector3.BACK*(p.x-t.x)
			geo._quad(x+a*p.x,x+b*p.x,y+b*t.x,y+a*t.x,[DARK,CASE,BRASS,STEEL,DARK,CASE,BRASS,STEEL,DARK][j],normal)
		var print_at:=q+Vector3.BACK*0.0035
		geo._rod(print_at+a*0.115,print_at+a*(0.125 if i%4==0 else 0.119),0.0012 if i%4==0 else 0.00064,PAINT,4)
		if i%8==4: geo._rod(print_at+a*0.125,print_at+a*0.125+Vector3.BACK*0.0017,0.0024,EDGE,6)

func _aperture(round_:bool):
	var outline:=PackedVector2Array()
	if round_:
		for i in 64: outline.append(Vector2.UP.rotated(TAU*i/64)*RADIUS)
	else:
		outline=PackedVector2Array([Vector2(-0.108,-0.062),Vector2(0.108,-0.062),Vector2(0.108,0.058),
			Vector2(0.074,0.088),Vector2(-0.074,0.088),Vector2(-0.108,0.058)])
	var mesh:=ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES,telescope if round_ else reflector)
	for i in outline.size():
		for v:Vector2 in [Vector2.ZERO,outline[i],outline[(i+1)%outline.size()]]:
			mesh.surface_set_uv(Vector2(0.5+v.x/(RADIUS*2.0),0.5-v.y/(RADIUS*2.0)))
			mesh.surface_add_vertex(Vector3(v.x,v.y,-0.504 if round_ else GLASS_Z-0.372*v.y))
	mesh.surface_end()
	var glass:=MeshInstance3D.new()
	glass.mesh=mesh
	glass.layers=2
	glass.name="Objective" if round_ else "Combiner"
	glass.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(eyepiece if round_ else self).add_child(glass)

func _make_scope():
	# Only render the second, downward-looking view while sighting a drop.
	scope=SubViewport.new()
	scope.name="Mirror view"
	scope.size=Vector2i(640,640)
	scope.world_3d=get_world_3d()
	scope.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(scope)
	downward=Camera3D.new()
	downward.near=0.25
	downward.far=19000
	downward.fov=SCOPE_FOV
	downward.cull_mask=1
	scope.add_child(downward)
	downward.current=true
	telescope.set_shader_parameter("scope",scope.get_texture())


func selected(g)->int:
	return 0 if gun else MODES.find(g.war.weapon)

func reset():
	gun=false
	last_frame=-1
	_key.clear()
	sleep()

func sleep():
	if scope!=null:scope.render_target_update_mode=SubViewport.UPDATE_DISABLED
	active_scope=false
	eyepiece.visible=false

func scale_value(index:int)->float:
	var k:float=knobs[index]
	match index:
		0: return 420.0+40.0*k
		1: return 30.0+5.0*k
		2: return 35.0+5.0*k
		_: return k*1.25

func reading(index:int)->String:
	var value:=scale_value(index)
	match index:
		0: return "测距环 %.0f m"%value
		1: return "下偏 %.0f mrad"%value
		2: return "镜轴下倾 %.0f°"%value
		_: return "偏角 %+.2f°"%value

func adjust(g,step:int):
	var i:=selected(g)
	knobs[i]=clampi(knobs[i]+step,-6,6)
	g.f.notify(reading(i),1.6)

func switch_assist(g):
	assist=not assist
	g.f.notify("光学辅助开启" if assist else "手动刻度  /  [ ] 调表",1.9)

func _angular(basis_:Basis,delta:Vector3)->Vector2:
	var v:=basis_.transposed()*delta
	if v.z>=-0.01:return Vector2(9,9)
	return Vector2(v.x,v.y)/-v.z

func _water_lead(g,eye:Vector3,ship)->void:
	var f=g.f
	var heading:=Vector3(f.vel.x,0,f.vel.z).normalized()
	entry=_angular(f.body,impact-eye)
	var track:=impact+heading*1250
	var predicted:Vector3=track
	if ship!=null:
		# Iterate in the mission's simplified straight-running torpedo model.
		var fall:float=(impact-f.p).slide(Vector3.UP).length()/maxf(1,Vector2(f.vel.x,f.vel.z).length())
		var time:float=ship.pos.distance_to(impact)/26.0
		for i in 5: time=(ship.pos+ship.vel*(fall+time)-impact).length()/26.0
		predicted=ship.pos+ship.vel*(fall+time)
		if time>99.0 or time*26.0<170.0:valid=false
	lead=_angular(f.body,track-eye)
	aim=_angular(f.body,predicted-eye)
	has_course=lead.length()<1.0
	has_mark=aim.length()<1.0

func _compute(g,eye:Vector3):
	var f=g.f
	var enemy=g.selected if g.ops.visible_target(g.selected) else null
	var ship=enemy if enemy in g.ships and not enemy.friendly else null
	var ref:float=ship.height if ship!=null and mode!=3 else 0.1
	var loaded:bool=f.ammo[MODES[mode]]>0
	valid=loaded and (mode!=3 or g.war.fish_ok()) and f.state=="air"
	impact=Vector3.INF
	has_mark=false
	has_course=false
	lead=Vector2.ZERO
	aim=Vector2.ZERO
	if assist and f.state=="air" and loaded:
		if mode==0:
			if enemy in g.planes and f.p.distance_to(enemy.pos)<1350.0:
				var age:float=f.p.distance_to(enemy.pos)/810.0
				var point:Vector3=enemy.pos+(enemy.vel-f.vel)*age+Vector3.UP*(4.905*age*age)
				aim=_angular(f.body,point-eye)
				has_mark=true
		else:
			var key:=[mode,ref,f.ammo[MODES[mode]],g.land!=null]
			# Terrain tracing can visit many ridge triangles. Refresh at
			# 15 Hz over islands, once per simulation tick over water.
			var delay:=4 if g.land!=null else 1
			var changed:bool=_point!=f.p or _cached_velocity!=f.vel or _cached_basis!=f.body
			if _key!=key or g.frames-last_frame>=delay or last_frame<0 or g.frames<last_frame or (changed and g.frames==last_frame):
				_key=key
				last_frame=g.frames
				_point=f.p
				_cached_velocity=f.vel
				_cached_basis=f.body
				_cached_hit=g.war.optical_impact(ref)
			impact=_cached_hit
			if impact.is_finite():
				if mode==3:_water_lead(g,eye,ship)
				else:
					aim=_angular(f.body,impact-eye)
					has_mark=true
	tilted=deg_to_rad(scale_value(2))
	if mode==2 and assist and impact.is_finite():
		var v:Vector3=f.body.transposed()*(impact-eye)
		# Elevation tracks fall angle. No azimuth steering or auto-release.
		tilted=clampf(atan2(-v.y,-v.z)+deg_to_rad(knobs[2]*2.0),0,1.535)
	optical_basis=f.body*Basis(Vector3.RIGHT,-tilted)
	if active_scope and has_mark:
		aim=_angular(optical_basis,impact-eye)

func update_view(g):
	mode=selected(g)
	var f=g.f
	var eye:Vector3=g.cam.position
	active_scope=mode==2 and g.zoom and f.state=="air"
	_compute(g,eye)
	eyepiece.visible=active_scope
	$Combiner.visible=not active_scope
	if active_scope and DisplayServer.get_name()!="headless":
		if scope==null:_make_scope()
		var res:=384 if g.low_spec else 640
		if scope.size.x!=res:scope.size=Vector2i(res,res)
		downward.global_transform=Transform3D(optical_basis,g.to_global(eye))
		scope.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	elif scope!=null:
		scope.render_target_update_mode=SubViewport.UPDATE_DISABLED
	var mat:=telescope if active_scope else reflector
	var detent:float=knobs[mode]*PI/16.0
	drum.rotation.z=-detent
	selector.rotation.z=-mode*PI/2
	var trim:=0.0
	if mode==1:trim=-scale_value(1)*0.001
	elif mode==2 and not active_scope:trim=-0.047-knobs[mode]*0.007
	mat.set_shader_parameter("mode",mode)
	mat.set_shader_parameter("trim",trim)
	mat.set_shader_parameter("side_trim",tan(deg_to_rad(scale_value(3))) if mode==3 else 0.0)
	mat.set_shader_parameter("span",15.12/scale_value(0))
	mat.set_shader_parameter("lamp",Color("ff7137") if g.japanese else _lamp)
	mat.set_shader_parameter("solution",aim)
	mat.set_shader_parameter("course",lead)
	mat.set_shader_parameter("entry",entry)
	mat.set_shader_parameter("has_mark",has_mark)
	mat.set_shader_parameter("has_course",has_course)
	mat.set_shader_parameter("aided",assist)
	mat.set_shader_parameter("valid",valid)

