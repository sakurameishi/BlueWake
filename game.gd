extends Node3D
const Flight=preload("res://flight.gd")
const Ship=preload("res://vessel.gd")
const Marine=preload("res://ships.gd")
const Enemy=preload("res://bandit.gd")
const Frame=preload("res://airframes.gd")
const Battle=preload("res://combat.gd")
const Sea=preload("res://seascape.gd")
const Effects=preload("res://effects.gd")
const Sound=preload("res://sound.gd")
const Cockpit=preload("res://cockpit.gd")
const Dashboard=preload("res://panel.gd")
var sky
var fx
var sound
var cockpit
var cam:Camera3D
var world:Node3D
var ui
var f
var aircraft
var war
var home
var flagship
var ships := []
var planes := []
var selected
var mode := "hangar"
var practice := false
var combat := false
var guidance := false
var navigate := false
var zoom := false
var view := 0
var sim_only := false
var frames := 0
var t := 0.0
var menu_time := 0.0
var seconds := 0.0
var smoke_t := 0.0
var low_spec := false
var rear := false
var show_info := true
var headless := DisplayServer.get_name()=="headless"
var cable_mesh:MeshInstance3D
var cable_geo:ImmediateMesh
var cable_mat:StandardMaterial3D

func _ready():
	seed(194503)
	sky=Sea.new()
	add_child(sky)
	sky.build()
	cam=Camera3D.new()
	cam.near=0.32
	cam.far=35000
	cam.current=true
	add_child(cam)
	cockpit=Cockpit.new()
	cam.add_child(cockpit)
	cockpit.build()
	sound=Sound.new()
	add_child(sound)
	restart(false,true)
	var layer := CanvasLayer.new()
	add_child(layer)
	ui=Dashboard.new()
	ui.g=self
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	look(0.0)
	sky.tick(0.0,cam.position)

func restart(drill:bool,menu:=false):
	if world!=null: world.free()
	world = Node3D.new()
	add_child(world)
	ships.clear()
	planes.clear()
	war = Battle.new(self)
	fx=Effects.new()
	world.add_child(fx)
	t=0
	frames=0
	seconds=0
	mode="hangar" if menu else "flying"
	practice=drill
	combat=false
	guidance=false
	navigate=drill
	zoom=false
	view=0
	rear=false
	home=add_ship("carrier",true,Vector3.ZERO,0)
	flagship=null
	if not drill:
		flagship=add_ship("carrier",false,Vector3(235,0,-5160),-0.11)
		add_ship("battleship",false,Vector3(1120,0,-4370),-0.14)
		add_ship("cruiser",false,Vector3(-945,0,-4520),-0.07)
		add_ship("destroyer",false,Vector3(-500,0,-3450),-0.16)
		add_ship("destroyer",false,Vector3(680,0,-3610),-0.08)
		new_enemy("fighter",Vector3(-820,415,-3540),PI,1)
		new_enemy("fighter",Vector3(680,610,-4240),PI,-1)
		new_enemy("bomber",Vector3(-85,280,-5690),PI,1)
		new_enemy("bomber",Vector3(232,300,-6460),PI,-1)
	selected=home if practice else flagship
	f=Flight.new()
	f.respot(home,drill)
	if drill:
		f.p += Vector3(44,12,0)
		f.hook=0
		f.hook_cmd=0
		f.notify("训练  /  先按 H 放尾钩，再向左修正，或按 L 接通进场辅助",8)
	aircraft=Frame.new()
	world.add_child(aircraft)
	aircraft.build("player")
	cable_mesh=MeshInstance3D.new()
	cable_geo=ImmediateMesh.new()
	cable_mesh.mesh=cable_geo
	cable_mat=StandardMaterial3D.new()
	cable_mat.albedo_color=Color("302a22")
	world.add_child(cable_mesh)
	sync_model()
	look(0.0)
	capture()

func capture():
	if headless: return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mode=="flying" else Input.MOUSE_MODE_VISIBLE

func add_ship(k:String,ally:bool,pos:Vector3,angle:float):
	var m=Marine.new()
	world.add_child(m)
	var ship=Ship.new()
	ship.setup(m,k,ally,pos,angle)
	ships.append(ship)
	return ship

func new_enemy(k:String,pos:Vector3,yaw:float,side:float):
	var m=Frame.new()
	world.add_child(m)
	var enemy=Enemy.new()
	enemy.setup(m,k,pos,yaw,side)
	planes.append(enemy)
	return enemy

func ship_down(ship):
	fx.explode(ship.pos+Vector3.UP*ship.height,21)
	if not ship.friendly:
		war.sinks+=1
		f.notify("确认击沉  /  "+ship.label,4)
		if ship==flagship:
			navigate=true
			selected=home
			f.notify("敌航母沉没  /  返回曙光号完成着舰",7)
		elif selected==ship: pick()
	else:
		f.die("母舰沉没，任务失败")

func pick():
	var choices := []
	for enemy in planes:
		if not enemy.dead and not enemy.gone: choices.append(enemy)
	for ship in ships:
		if not ship.friendly and not ship.sinking: choices.append(ship)
	if choices.is_empty():
		selected=home
		navigate=true
		return
	selected=choices[(choices.find(selected)+1)%choices.size()]
	navigate=false

func _notification(what):
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and mode=="flying" and not headless:
		pause_game()

func pause_game():
	mode="pause"
	sound.motor(0,false)
	capture()

func resume_game():
	mode="flying"
	capture()

func choose(i:int):
	if mode=="hangar":
		if i==0: restart(false)
		elif i==1: restart(true)
		elif i==2: get_tree().quit()
	elif mode=="pause":
		if i==0: resume_game()
		elif i==1: restart(practice)
		elif i==2: restart(false,true)
	elif mode in ["lost","clear"]:
		if i==0: restart(practice)
		elif i==1: restart(false,true)

func _input(ev):
	if headless and sim_only: return
	if ev is InputEventMouseMotion and mode=="flying":
		if not guidance and not rear:
			var sensitivity:=0.42 if zoom else 1.0
			f.point(ev.relative.x*sensitivity,ev.relative.y*sensitivity)
	if ev is InputEventMouseButton and ev.pressed:
		if mode!="flying" and ev.button_index==MOUSE_BUTTON_LEFT:
			choose(ui.button_at(ev.position))
		elif mode=="flying":
			if ev.button_index==MOUSE_BUTTON_WHEEL_UP: f.power=minf(f.power+0.05,1)
			if ev.button_index==MOUSE_BUTTON_WHEEL_DOWN: f.power=maxf(f.power-0.05,0)
	if not (ev is InputEventKey and ev.pressed and not ev.echo): return
	var key=ev.keycode
	if key==KEY_F3:
		low_spec=not low_spec
		get_viewport().msaa_3d=Viewport.MSAA_DISABLED if low_spec else Viewport.MSAA_2X
		for child in sky.get_children():
			if child is DirectionalLight3D: child.shadow_enabled=not low_spec
		f.notify("轻量画质" if low_spec else "标准画质")
		return
	if key==KEY_M:
		sound.toggle()
		return
	if mode!="flying":
		match key:
			KEY_ENTER,KEY_KP_ENTER: choose(0)
			KEY_T: if mode=="hangar": choose(1)
			KEY_R: if mode=="pause": choose(1)
			KEY_ESCAPE:
				if mode=="pause": resume_game()
				elif mode!="hangar": restart(false,true)
			KEY_BACKSPACE: if mode=="pause": restart(false,true)
		return
	match key:
		KEY_ESCAPE,KEY_F1: pause_game()
		KEY_TAB: pick()
		KEY_N:
			navigate=not navigate
			selected=home if navigate or practice else flagship
		KEY_V: view=(view+1)%3
		KEY_C: zoom=not zoom
		KEY_L: toggle_ils()
		KEY_1: war.weapon="rocket"
		KEY_2: war.weapon="bomb"
		KEY_3: war.weapon="torpedo"
		KEY_I: show_info=not show_info
		KEY_X:
			guidance=false
			f.operate(key,home)
		_: f.operate(key,home)

func toggle_ils():
	if guidance:
		guidance=false
		f.notify("已交还手动操纵")
		return
	var q:Vector3 = f.p-home.pos
	if f.state!="air" or q.z<300 or q.z>2700 or absf(q.x)>minf(260,q.z*0.12) or absf(f.heading)>0.46 or absf(f.p.y-17.55-(q.z-98)*0.079)>55 or f.speed<43 or f.speed>86:
		f.notify("进场辅助  /  从舰尾 0.3–2.7 km 向北对正，空速 155–310 km/h",5)
		return
	if f.gear_cmd!=1 or f.flap_cmd!=1 or f.hook_cmd!=1:
		f.notify("进场前请放下起落架 G、襟翼 F 和尾钩 H",4)
		return
	guidance=true
	navigate=true
	selected=home
	f.notify("进场辅助接通  /  L 交还操纵 · Shift 复飞")

func assist(_d:float):
	var q:Vector3 = f.p-home.pos
	var distance:=maxf(q.z-98.0,5)
	var relative_speed:float = maxf(1,-f.vel.z+home.vel.z)
	var time:float = maxf(1.0,distance/relative_speed)
	var aim:float = clampf(-q.x*1.75/maxf(120,distance),-0.24,0.24)
	f.target_h=aim
	var sink:float = clampf((f.p.y-17.55)/time + (f.p.y-17.55-0.079*distance)*0.085,0.8,6.7)
	f.target_p=-asin(sink/maxf(42.0,f.speed))
	var feed:float = 0.24 + (f.ammo.torpedo-1)*0.022 + (f.ammo.bomb-2)*0.008 + (f.ammo.rocket-8)*0.0012
	f.power=clampf(feed+(51.0-f.speed)*0.085,0,1)
	if q.z<270 and (absf(q.x)>9 or absf(f.bank)>0.28 or f.speed>62 or f.speed<44 or absf(f.p.y-17.55-0.079*distance)>10):
		wave_off()

func wave_off():
	guidance=false
	f.target_p=0.17
	f.power=1
	f.target_h=0
	f.notify("进场不稳  /  全油门复飞",4)

func _physics_process(d:float):
	if sim_only or mode!="flying": return
	if guidance and Input.is_key_pressed(KEY_SHIFT): wave_off()
	var boost := Input.is_key_pressed(KEY_SHIFT)
	var throttle := float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S))
	var turn := float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A))
	var rudder := float(Input.is_key_pressed(KEY_E))-float(Input.is_key_pressed(KEY_Q))
	var dive := float(Input.is_key_pressed(KEY_UP))-float(Input.is_key_pressed(KEY_DOWN))
	rear=Input.is_key_pressed(KEY_Z)
	var braking := Input.is_key_pressed(KEY_B)
	if guidance: turn=0; rudder=0; dive=0; throttle=0
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): war.shoot()
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_key_pressed(KEY_SPACE): war.drop()
	simulate(d,throttle,turn,rudder,dive,boost,braking)

func simulate(d:float,throttle:=0.0,turn:=0.0,rudder:=0.0,dive:=0.0,boost:=false,braking:=false):
	frames+=1
	t+=d
	seconds+=d
	if guidance: assist(d)
	if f.launches>0 and not practice: combat=true
	for s in ships: s.update(d,self)
	var before:String = f.state
	f.step(d,home,throttle,turn,rudder,dive,boost,braking)
	if before=="air" and f.state!="air": guidance=false
	if before!="air" and f.state=="air" and not practice and not flagship.sinking:
		navigate=false
		selected=flagship
	if f.state=="wire" and before!="wire": sound.play("wire")
	if combat:
		for a in planes: a.update(d,self)
		if selected in planes and selected.dead: pick()
		if f.state=="air":
			for s in ships:
				if s.friendly or s.sinking or f.p.y>58: continue
				if s.segment(f.p-f.vel*d,f.p,1.45).size()>0: f.die("与敌舰相撞")
		if not home.usable() and not home.sinking: f.die("母舰飞行甲板失去作业能力")
	war.step(d)
	smoke_t-=d
	if f.hp.engine<0.55 and smoke_t<=0:
		fx.smoke(f.p-f.body.z*2.2,1.1,f.hp.engine<=0.15)
		smoke_t=0.1
	sync_model()
	fx.step(d,ships,cam.position)
	if f.state=="dead":
		mode="lost"
		sound.play("boom",0.8)
		capture()
	elif (practice and f.state=="deck" and f.recoveries>0) or (not practice and flagship.sinking and f.state=="parked"):
		mode="clear"
		capture()

func sync_model():
	aircraft.transform=Transform3D(f.body,f.p)
	aircraft.pose(t,f.rpm,f.gear,f.hook,f.flaps,f.roll_cmd,f.pitch_cmd,f.ammo,f.hp)
	home.model.set_wire(f.cable if f.state in ["wire","parked"] else -1)
	cable_geo.clear_surfaces()
	if f.state=="wire" or f.state=="parked":
		var tip:Vector3 = f.p+f.body*Vector3(0,-1.7,5.85)
		tip.y=maxf(16.12,tip.y)
		for side in [-1,1]:
			var base:Vector3 = home.pos + Vector3(15.9*side,16.12,Flight.WIRES[f.cable])
			cable_geo.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,cable_mat)
			for p in [base,tip]:
				cable_geo.surface_add_vertex(p+Vector3(0.082,0.06,0))
				cable_geo.surface_add_vertex(p-Vector3(0.082,0.06,0))
			cable_geo.surface_end()

func _process(d:float):
	if sim_only: return
	if mode=="hangar": menu_time+=d
	if mode=="flying" or mode=="hangar":
		look(d)
		sky.tick(t if mode!="hangar" else menu_time,cam.position)
	sound.motor(f.rpm,mode=="flying" and f.state!="service" and f.hp.engine>0)
	ui.queue_redraw()

func look(d:float):
	cockpit.visible = (view==1 and not rear and mode!="hangar")
	cam.near=0.12 if cockpit.visible else 0.32
	if cockpit.visible: cockpit.update_gauges(f.speed,f.p.y,f.power,f.bank,f.heading,f.vel.y)
	if mode=="hangar":
		var phase:=sin(menu_time*0.22)
		cam.fov=37
		cam.position=f.p+Vector3(12.4+phase*0.55,4.15+0.32*phase,-13.85+phase*0.45)
		cam.look_at(f.p+Vector3(4.95,0.53,0))
		return
	aircraft.visible=view!=1 or rear
	var orient:=Basis(Vector3.UP,-f.heading)*Basis(Vector3.RIGHT,f.pitch)
	var place:Vector3
	var dest:Vector3
	var up:Vector3
	var fov:=55.0
	if rear:
		place=f.p+orient*Vector3(0,4.4,-17.8)
		dest=f.p+orient*Vector3(0,1.6,3)
		up=orient.y
	elif view==1:
		place=f.p+f.body*Vector3(0,0.94,-1.3)
		dest=place-f.body.z*75
		up=f.body.y
		fov=65
	else:
		var far_cam:=view==2
		var follow := orient*Basis(Vector3.BACK,-f.bank*0.25)
		place=f.p+follow*(Vector3(0,8.7,28) if far_cam else Vector3(0,5.35,16.2))
		dest=f.p+follow*Vector3(0,2.45,-8.0)
		up=follow.y
		if zoom:
			place=f.p+follow*Vector3(0,4.1,10.9)
			dest=f.p-f.body.z*420
	if zoom: fov=27
	cam.fov=lerpf(cam.fov,fov,minf(1,d*11)) if d>0 else fov
	cam.position=place
	cam.position.y=maxf(cam.position.y,1.1)
	if absf(place.x-home.pos.x)<18 and absf(place.z-home.pos.z)<128: cam.position.y=maxf(16.8,cam.position.y)
	cam.look_at(dest,up)
