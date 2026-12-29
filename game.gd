extends Node3D
const Flight=preload("res://flight.gd")
const Ship=preload("res://vessel.gd")
const Marine=preload("res://ships.gd")
const Enemy=preload("res://bandit.gd")
const Frame=preload("res://airframes.gd")
const Battle=preload("res://combat.gd")
const Surface=preload("res://surface.gd")
var fleet
var raids
var land
const IslandOps=preload("res://island_ops.gd")
const Sea=preload("res://seascape.gd")
const Effects=preload("res://effects.gd")
const FlightAudio=preload("res://flight_audio.gd")
const Sound=preload("res://sound.gd")
const Cockpit=preload("res://cockpit.gd")
const Dashboard=preload("res://panel.gd")
const Ops=preload("res://operations.gd")
const Squadron=preload("res://squadron.gd")
const Chart=preload("res://chart.gd")
const Controls=preload("res://controls.gd")
const Pilot=preload("res://pilot_input.gd")
const Aftermath=preload("res://aftermath.gd")
const Wreckage=preload("res://wreckage.gd")
var controls
var pilot
var school
var pointer
var maneuver
var previous_mode:="hangar"
var japanese:=false
var wreckage
var crash
var ops
var wing
var chart
var allies:=[]
var records:={}
var loadout:=0
var guns_safe:=false
var sky
var fx
var sound
var ambience=FlightAudio.new()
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
const SORTIE_LIMIT := 3
var reserves := SORTIE_LIMIT-1
var support_ordered := false
var practice := false
var combat := false
var guidance := false
var navigate := false
var zoom := false
var view := 0
var chase_heading := 0.0
var _chase_lag := 0.0
var _chase_level := Basis.IDENTITY
var _level_return := false
var online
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
	controls=Controls.new(self)
	pilot=Pilot.new(self)
	school=preload("res://acro_school.gd").new(self)
	pointer=preload("res://pointer_roll.gd").new(self)
	maneuver=preload("res://acro_assist.gd").new(self)
	if not headless:
		var cfg:=ConfigFile.new()
		if cfg.load("user://flight_records.cfg")==OK:
			for code in ["strike","defend","escort","recon","training","fleet","jp_fleet","jp_strike","jp_defend","jp_escort","jp_recon","jp_training","iwo","jp_iwo","okinawa","jp_okinawa"]:
				records[code]=clampi(int(cfg.get_value("stars",code,0)),0,3)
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
	online=preload("res://net_client.gd").new(self)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	look(0.0)
	sky.tick(0.0,cam.position)

func carrier_name()->String:
	return "朝凪号" if japanese else "曙光号"

func record_id(id:String)->String:
	return "jp_"+id if japanese else id

func flip_side():
	if mode!="hangar": return
	var last:int=pilot.cursor
	japanese=not japanese
	restart(false,true)
	pilot.cursor=last

func restart(drill:bool,menu:=false,sortie:="strike"):
	pointer.reset()
	maneuver.reset()
	school.active=false
	school.demo.playing=false
	_level_return=false
	_chase_lag=0.0
	sound.reset_scene()
	ambience.reset()
	if world!=null: world.free()
	land=null
	world = Node3D.new()
	add_child(world)
	ships.clear()
	planes.clear()
	allies.clear()
	pilot.cursor=0
	crash=Aftermath.new(self)
	wreckage=Wreckage.new()
	world.add_child(wreckage)
	ops=Ops.new(self,"training" if drill else sortie)
	wing=Squadron.new(self)
	raids=preload("res://air_battle.gd").new()
	chart=Chart.new(self)
	loadout=0
	guns_safe=false
	war = Battle.new(self)
	cockpit.sight.reset()
	fleet = Surface.new(self) if sortie=="fleet" and not drill else null
	fx=Effects.new()
	world.add_child(fx)
	t=0
	frames=0
	seconds=0
	mode="hangar" if menu else "flying"
	practice=drill
	reserves=0 if practice else SORTIE_LIMIT-1
	support_ordered=false
	combat=false
	guidance=false
	navigate=drill
	zoom=false
	view=0
	rear=false
	home=add_ship("carrier",true,Vector3.ZERO,0)
	flagship=null
	f=Flight.new()
	f.japanese=japanese
	if online!=null and online.active: online.prepare()
	f.respot(home,drill)
	if ops.id in Ops.LAND:
		land=IslandOps.new()
		world.add_child(land)
		chart=preload("res://ground_chart.gd").new(self)
		apply_loadout()
	if online!=null and online.active:
		online.build_scene()
	else:
		ops.deploy()
		selected=ops.recommended()
	if drill:
		f.p += Vector3(44,12,0)
		f.hook=0
		f.hook_cmd=0
		f.notify("训练  /  先按 H 放尾钩，再向左修正，或按 L 接通进场辅助",8)
	aircraft=Frame.new()
	world.add_child(aircraft)
	aircraft.build("player",japanese)
	aircraft.stabilize_player_shading()
	cable_mesh=MeshInstance3D.new()
	cable_geo=ImmediateMesh.new()
	cable_mesh.mesh=cable_geo
	cable_mat=StandardMaterial3D.new()
	cable_mat.albedo_color=Flight.WIRE_PAINT
	cable_mat.roughness=0.67
	cable_mat.metallic=0.14
	cable_mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	ship.setup(m,k,ally,pos,angle,japanese)
	ships.append(ship)
	return ship

func new_enemy(k:String,pos:Vector3,yaw:float,side:float,from_deck:=false):
	var m=Frame.new()
	world.add_child(m)
	var enemy=Enemy.new()
	enemy.setup(m,k,pos,yaw,side,japanese,from_deck)
	planes.append(enemy)
	return enemy

func ship_down(ship):
	# Flooding alone does not detonate the magazine. The hit owns its blast.
	if not ship.friendly:
		war.sinks+=1
		if ops.contact: f.notify("确认击沉  /  "+ship.label,4)
		ops.on_sink(ship)
	elif ship==home:
		f.fail("母舰沉没，任务失败")
	else:
		ops.radio("舰队  /  "+ship.label+" 沉没。")

func open_chart():
	if mode!="flying" or practice: return
	pilot.cursor=0
	mode="chart"
	chart.scroll=0
	sound.motor(0,false)
	capture()

func close_chart():
	if land!=null: chart.reset_view()
	if mode!="chart": return
	guns_safe=true
	resume_game()

func order(kind:String)->bool:
	if practice or mode!="chart": return false
	var accepted:bool=wing.dispatch(kind)
	if accepted:
		if land!=null and kind=="ground": land.authorize_airstrike()
		support_ordered=true
		if not sound.muted: ambience.command_pending=true
	return accepted

func apply_loadout():
	cockpit.sight.gun=false
	if land!=null:
		f.ammo=Flight.FULL.duplicate()
		f.ammo.torpedo=0
		f.ammo.gun=[480,720,600][loadout]
		f.ammo.bomb=[2,0,2][loadout]
		f.ammo.rocket=[8,8,2][loadout]
		war.weapon="bomb" if loadout==2 else "rocket"
		war.heat=0
		war.overheated=false
		return
	if loadout==0:
		f.ammo=Flight.FULL.duplicate()
	elif loadout==1:
		f.ammo={"gun":720,"rocket":4,"bomb":0,"torpedo":0}
	else:
		f.ammo={"gun":480,"rocket":2,"bomb":0,"torpedo":1}
	war.weapon="torpedo" if loadout==2 else "rocket"
	war.heat=0.0
	war.overheated=false

func loadout_name()->String:
	if land!=null: return ["对地支援","低空扫射","俯冲轰炸"][loadout]
	return ["混合对舰","轻装截击","低空雷击"][loadout]

func change_loadout():
	if practice: return
	if f.state!="deck" or not f.brakes or f.ground_v>0.1:
		f.notify("只可在起飞位停稳并拉起轮刹后更换挂载。")
		return
	loadout=(loadout+1)%3
	apply_loadout()
	f.notify("挂载  /  "+loadout_name())
	sync_model()

func pick(delta:=1):
	var choices := []
	if land!=null and not ops.done: choices.append(land)
	for enemy in planes:
		if not enemy.dead and not enemy.gone: choices.append(enemy)
	for ship in ships:
		if not f.runway and not ship.friendly and ops.visible_target(ship): choices.append(ship)
	if choices.is_empty():
		selected=home
		navigate=true
		return
	selected=choices[posmod(choices.find(selected)+delta,choices.size())]
	navigate=false

func _notification(what):
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and mode=="flying" and not headless:
		if online!=null and online.active:
			guns_safe=true
			return
		pause_game()

func pause_game():
	pilot.cursor=0
	mode="pause"
	sound.motor(0,false)
	capture()

func resume_game():
	guns_safe=true
	mode="flying"
	capture()

func open_controls():
	if mode not in ["flying","hangar","pause"]: return
	previous_mode=mode
	mode="controls"
	sound.motor(0,false)
	capture()

func close_controls():
	mode=previous_mode
	guns_safe=true
	capture()

func pad_button(button:int):
	pilot.press(button)

func steering(keys:Vector2,stick:Vector2)->Vector2:
	if controls.invert_y: stick.y=-stick.y
	return (keys*controls.key_gain+stick*controls.pad_gain).clampf(-1.6,1.6)

func launch_support():
	# One first flight per battle. An order or recall on the planning map
	# takes precedence, and replacements never create extra squadrons.
	if practice or support_ordered or ops.done: return
	support_ordered=true
	var task:="escort"
	if ops.id in ["defend","fleet"]: task="cap"
	elif ops.id=="recon": task="scout"
	wing.dispatch(task,true)

func _debrief(next:String):
	pilot.cursor=0
	mode=next
	sound.motor(0,false)
	capture()

func finish_crash():
	if mode!="crash" or crash.impact_time<0: return
	# Keep the entire impact shot, even when the last strike sank the target.
	if ops.stars>0 or (ops.done and home.usable() and not f.mission_failed):
		ops.grade()
		_debrief("clear")
		return
	if not home.usable() and not practice:
		f.fail("母舰已无法放飞替补机")
	if not practice and not f.mission_failed and ops.id=="escort":
		ops._escort()
		if ops.done:
			ops.grade()
			_debrief("clear")
			return
	_debrief("reserve" if reserves>0 and not f.mission_failed else "lost")

func replace_aircraft():
	pointer.reset()
	maneuver.reset()
	if mode!="reserve" or reserves<=0 or not home.usable() or f.mission_failed: return
	reserves-=1
	# Keep the pilot object (AI targets refer to it), battle clocks, ordnance,
	# unit damage, existing wrecks, capture progress and all combat credits.
	sound.reset_scene()
	ambience.reset()
	crash=Aftermath.new(self)
	f.respot(home)
	f.reason=""
	f.timer=0
	f.message_time=0
	war.cooldown=0
	war.heavy_cd=0
	war.hit_time=0
	smoke_t=0
	apply_loadout()
	view=0
	zoom=false
	rear=false
	guidance=false
	navigate=false
	selected=ops.recommended()
	pilot.cursor=0
	resume_game()
	sync_model()
	look(0)
	f.notify("替补机已就位  /  B 松开轮刹，Shift 全油门起飞",5)
	ops.radio("飞行甲板  /  "+("最后一架，注意安全。" if reserves==0 else "战斗继续，另有一架备用。"))

func _finish_service():
	# Keep the battle, pilot credit, remaining lives and old projectiles.
	# AI targeting the pilot retains its Flight reference.
	apply_loadout()
	war.cooldown=0
	war.heavy_cd=0
	war.hit_time=0
	war.last_hit=""
	guns_safe=true
	smoke_t=0
	view=0
	zoom=false
	rear=false
	guidance=false
	navigate=false
	selected=ops.recommended()
	f.notify("新机就位  /  满油满弹，按 B 松开轮刹",4)

func _resolve_sortie(old:Vector3,d:float,contact:Array):
	if f.state=="dead":
		if not f.mission_failed:
			pilot.cursor=0
			crash.begin(old,d,contact)
		else: _debrief("clear" if ops.stars>0 else "lost")
		return
	if practice:
		if f.recoveries>0 and f.state=="parked":
			ops.grade(true)
			_debrief("clear")
		return
	if not ops.done:
		if f.state=="parked" and f.begin_service(home):
			guidance=false
			guns_safe=true
		return
	if f.state=="parked" or (f.state=="deck" and f.brakes and f.ground_v<0.05):
		ops.grade(f.state=="parked")
		_debrief("clear")
	elif ops.stars==0:
		ops.grade()
		_debrief("victory")

func choose(i:int):
	if mode=="hangar" and i==12:
		school.start()
		return
	if mode=="hangar" and i==11:
		online.open()
		return
	if i==(8 if mode=="hangar" else 6):
		open_controls()
		return
	if i==7:
		flip_side()
		return
	if mode=="hangar":
		if i in [9,10]: restart(false,false,Ops.LAND[i-9])
		elif i==0: restart(false)
		elif i>=1 and i<Ops.IDS.size(): restart(false,false,Ops.IDS[i])
		elif i==5: restart(true)
		elif i==6: get_tree().quit()
	elif mode=="pause":
		if i==0: resume_game()
		elif i==1:
			if school.active:
				resume_game()
				school.retry()
			elif ops.stars>0: _debrief("clear")
			else: restart(practice,false,ops.id)
		elif i==2: restart(false,true)
	elif mode=="victory":
		if i==0: _debrief("clear")
		elif i==1:
			pilot.cursor=0
			resume_game()
			f.notify("胜利已记录  /  返舰挂索，按 Esc 可直接结算",6)
	elif mode=="reserve":
		if i==0: replace_aircraft()
		elif i==1: restart(false,true)
	elif mode in ["lost","clear"]:
		if i==0: restart(practice,false,ops.id)
		elif i==1: restart(false,true)

func _input(ev):
	if headless and sim_only: return
	if online!=null and online.handle(ev): return
	if mode=="flying" and f.state=="service": return
	if mode=="controls":
		controls.handle(ev)
		return
	if mode=="chart" and land!=null and chart.orbit_event(ev): return
	if ev is InputEventJoypadButton:
		if ev.pressed and ev.device==controls.joy_id(): pad_button(ev.button_index)
		return
	if mode=="crash":
		if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER]: crash.skip()
		return
	if ev is InputEventMouseMotion or ev is InputEventMouseButton: pilot.menu_active=false
	if mode=="flying" and (school.active and school.demo.playing or maneuver.running) and (ev is InputEventMouseMotion or ev is InputEventMouseButton):return
	if ev is InputEventMouseMotion and mode=="flying":
		if not guidance and not rear:
			var sensitivity:float=controls.mouse_gain*(0.42 if zoom else 1.0)
			pointer.point(ev.relative.x*sensitivity,ev.relative.y*sensitivity*(-1 if controls.invert_y else 1))
	if ev is InputEventMouseButton and ev.pressed:
		if mode=="chart":
			if ev.button_index==MOUSE_BUTTON_LEFT: chart.click(ev.position)
			if ev.button_index==MOUSE_BUTTON_WHEEL_UP: chart.scroll=mini(chart.scroll+1,maxi(0,ops.messages.size()-3))
			if ev.button_index==MOUSE_BUTTON_WHEEL_DOWN: chart.scroll=maxi(0,chart.scroll-1)
			return
		if mode!="flying" and ev.button_index==MOUSE_BUTTON_LEFT:
			choose(ui.button_at(ev.position))
		elif mode=="flying":
			if ev.button_index==MOUSE_BUTTON_WHEEL_UP: f.power=minf(f.power+0.05,1)
			if ev.button_index==MOUSE_BUTTON_WHEEL_DOWN: f.power=maxf(f.power-0.05,0)
	if not (ev is InputEventKey and ev.pressed and not ev.echo): return
	var key=ev.keycode
	if key==KEY_F2:
		open_controls()
		return
	if key==KEY_P and mode=="hangar":
		flip_side()
		return
	if key==KEY_F3:
		low_spec=not low_spec
		get_viewport().msaa_3d=Viewport.MSAA_DISABLED if low_spec else Viewport.MSAA_2X
		for child in sky.get_children():
			if child is DirectionalLight3D: child.shadow_enabled=not low_spec
		f.notify("轻量画质" if low_spec else "标准画质")
		return
	if key==KEY_M:
		sound.toggle()
		ambience.reset()
		return
	if mode=="chart":
		if land!=null and key==KEY_ESCAPE and chart.inspect_site: chart.reset_view()
		elif key in [KEY_ESCAPE,KEY_O]: close_chart()
		else: chart.key(key)
		return
	if mode=="hangar" and key in [KEY_6,KEY_7,KEY_8,KEY_9]:
		choose(9+key-KEY_6)
		return
	if mode=="hangar" and key>=KEY_1 and key<=KEY_5:
		choose(key-KEY_1)
		return
	if mode!="flying":
		match key:
			KEY_ENTER,KEY_KP_ENTER: choose(0)
			KEY_T: if mode=="hangar": choose(5)
			KEY_R: if mode in ["pause","victory"]: choose(1)
			KEY_ESCAPE:
				if mode=="pause": resume_game()
				elif mode=="victory": choose(0)
				elif mode!="hangar": restart(false,true)
			KEY_BACKSPACE: if mode=="pause": restart(false,true)
		return
	flight_key(key)

func flight_key(key:int):
	if school.active:
		match key:
			KEY_ESCAPE:
				restart(false,true)
				pilot.cursor=12
			KEY_1,KEY_2,KEY_3: school.switch_lesson(key-KEY_1+1)
			KEY_P: school.watch()
			KEY_SPACE: school.pause_demo()
			KEY_T: school.retry()
			KEY_R: f.notify("飞行教学已启用手飞",1.5)
			KEY_V: view=(view+1)%3
			KEY_C: zoom=not zoom
			KEY_X: f.operate(key,home)
			KEY_F1: pause_game()
			KEY_L: f.notify("手飞时无法接通进场辅助",2.0)
		return
	if maneuver.running and key in [KEY_R,KEY_X]:
		maneuver.cancel()
		return
	if maneuver.running and key in [KEY_G,KEY_F,KEY_H,KEY_L]:
		f.notify("按 X 接管飞机后再操作",1.3)
		return
	if pointer.active and key in [KEY_R,KEY_X]:
		if key==KEY_X:pointer.level()
		else:
			pointer.reset()
			f.notify("已接管手飞",1.5)
		return
	if online!=null and online.active and not (key==KEY_L and f.manual_flight) and online.command(key): return
	if key in [KEY_1,KEY_2] or (key==KEY_3 and land==null): cockpit.sight.gun=false
	match key:
		KEY_0:
			cockpit.sight.gun=true
			f.notify("机炮瞄具  /  左键开火，挂载选择保持不变",1.9)
		KEY_Y: cockpit.sight.switch_assist(self)
		KEY_BRACKETLEFT,KEY_BRACKETRIGHT: cockpit.sight.adjust(self,1 if key==KEY_BRACKETRIGHT else -1)
		KEY_ESCAPE,KEY_F1: pause_game()
		KEY_TAB: pick()
		KEY_O: open_chart()
		KEY_J: change_loadout()
		KEY_N:
			navigate=not navigate
			selected=home if navigate or practice else ops.recommended()
		KEY_V: view=(view+1)%3
		KEY_C: zoom=not zoom
		KEY_R:
			if f.set_manual(not f.manual_flight): guidance=false
		KEY_L: toggle_ils()
		KEY_1: war.weapon="rocket"
		KEY_2: war.weapon="bomb"
		KEY_3:
			if land==null: war.weapon="torpedo"
			else: f.notify("陆战仅携带对地武器")
		KEY_I: show_info=not show_info
		KEY_X:
			guidance=false
			f.operate(key,home)
		_: f.operate(key,home)

func toggle_ils():
	if f.manual_flight:
		f.notify("手飞时无法接通进场辅助，请先恢复指向飞行",2.5)
		return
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
	ops.assisted=true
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
	# Below the glide path after a slow damaged turn, recover speed first,
	# then permit a shallow climb. The same final wave-off limits still apply.
	var height:float = f.p.y-17.55
	var climb_limit := 2.5 * smoothstep(0.0,5.0,f.speed-f.stall_speed())
	var sink := clampf(height/time + (height-0.079*distance)*0.12,-climb_limit,6.7)
	f.target_p=-asin(sink/maxf(42.0,f.speed))+clampf((1-f.hp.tail)*0.043/(2.15*maxf(f.hp.tail,0.1)),0,0.075)
	var feed:float = 0.24 + (f.ammo.torpedo-1)*0.022 + (f.ammo.bomb-2)*0.008 + (f.ammo.rocket-8)*0.0012
	var speed_ref:float=f.approach_speed()
	feed+=(2-f.hp.left-f.hp.right)*0.23+(speed_ref-51.0)*0.006
	feed/=maxf(0.35,0.23+0.77*f.hp.engine)
	f.power=clampf(feed+(speed_ref-f.speed)*0.085,0,1)
	if q.z<270 and (absf(q.x)>9 or absf(f.bank)>0.28 or f.speed>62 or f.speed<44 or absf(f.p.y-17.55-0.079*distance)>10):
		wave_off()

func wave_off():
	guidance=false
	f.target_p=0.17
	f.power=1
	f.target_h=0
	f.notify("进场不稳  /  全油门复飞",4)

func _physics_process(d:float):
	if sim_only: return
	if online!=null and (mode=="connect" or online.active): online.poll()
	if mode=="crash":
		# Fast forward still integrates every collision at the normal physics rate.
		var times:=1
		if crash.impact_time<0: times=8 if crash.accelerating else (4 if f.p.y>380 or crash.age>9.0 else 1)
		for i in times:
			if mode!="crash": break
			simulate(d)
			if crash.impact_time>=0: break
	elif mode=="flying": pilot.tick(d)

func airborne_allies()->int:
	var count:=0
	for a in allies:
		if a.gone or a.dead or a.staged or a.state in ["launch","rollout","wire","secure","tow"]: continue
		count+=1
	return count

func airborne_units(d:float):
	if not combat: return
	raids.step(self,d)
	wing.step(d)
	for a in planes: a.update(d,self)

func simulate(d:float,throttle:=0.0,turn:=0.0,rudder:=0.0,dive:=0.0,boost:=false,braking:=false):
	frames+=1
	t+=d
	seconds+=d
	if mode=="crash":
		if fleet!=null and combat: fleet.step(d)
		if land!=null and combat: land.step(d)
		for s in ships: s.update(d,self)
		airborne_units(d)
		war.step(d)
		crash.step(d)
		wreckage.step(d,fx)
		fx.step(d,ships,cam.position)
		return
	if guidance: assist(d)
	if f.launches>0 and not practice and not combat:
		combat=true
		raids.start(self)
		launch_support()
		wing.enable_rotation()
	if fleet!=null and combat: fleet.step(d)
	for s in ships: s.update(d,self)
	if fleet!=null and combat and frames%240==0: chart.sample_tracks()
	if not combat and not practice:
		# Keep deferred air formations relative to the flight deck before the first launch.
		for a in planes+allies:
			if a.gone or a.dead: continue
			a.pos+=home.vel*d
			a.model.position=a.pos

	var old:Vector3=f.p
	var contact:=[]
	var before:String = f.state
	f.step(d,home,throttle,turn,rudder,dive,boost,braking,guidance)
	if before=="air" and f.state!="air": guidance=false
	if before=="service" and f.state=="deck": _finish_service()
	if before!="air" and f.state=="air" and not practice and not ops.done:
		navigate=false
		if selected==home or not ops.visible_target(selected): selected=ops.recommended()
	if before=="air" and f.state=="rollout": sound.play("touch",clampf(0.47+f.touchdown*0.105,0.5,1.05))
	if f.state=="wire" and before!="wire": sound.play("wire")
	if combat:
		airborne_units(d)
		if selected in planes and (selected.dead or selected.gone): selected=ops.recommended()
		if f.state=="air":
			contact=crash.sweep(old,f.p,d,false)
			if not contact.is_empty():
				if contact[1]=="ground": f.die("撞击陆地")
				else: f.die("撞上友舰" if contact[0]!=null and contact[0].friendly else "撞上敌舰")
		if not home.usable() and not home.sinking: f.fail("母舰飞行甲板失去作业能力")
	war.step(d)
	if land!=null and combat: land.step(d)
	if not school.active: ops.tick(d)
	smoke_t-=d
	if f.hp.engine<=0.15 and f.state=="air":
		fx.falling_trail(f.p-f.body.z*2.2,f.vel,d,true)
	elif f.hp.engine<0.55 and f.state!="dead" and smoke_t<=0:
		fx.smoke(f.p-f.body.z*2.2,1.1,false)
		smoke_t=0.1
	sync_model()
	if school.active: school.tick(d)
	else: _resolve_sortie(old,d,contact)
	wreckage.step(d,fx)
	fx.step(d,ships,cam.position)

func sync_model():
	aircraft.transform=Transform3D(f.body,f.p)
	aircraft.pose(t,f.rpm,f.gear,f.hook,f.flaps,f.roll_cmd,f.pitch_cmd,f.ammo,f.hp)
	aircraft.set_rudder(f.rudder_angle)
	aircraft.set_undercarriage(f)
	_sync_wires()

func _sync_wires():
	if f.runway: return
	var lift:=0.0
	var pull:=0.0
	match f.state:
		"air":
			# Raise on an approach from astern, even if the pilot forgot the hook.
			lift=smoothstep(0.0,100.0,f.p.z-home.pos.z)
		"rollout": lift=1.0
		"wire","parked":
			lift=1.0
			pull=1.0
		"service":
			pull=smoothstep(Flight.SERVICE_UNHOOK,Flight.SERVICE_TIME,f.timer)
			lift=smoothstep(Flight.SERVICE_FLAT,Flight.SERVICE_UNHOOK,f.timer)
	var engaged:int=f.cable if pull>0.0 else -1
	var guest:=false
	if engaged<0 and not practice:
		lift=maxf(lift,wing.wire_lift())
		if wing.wire_pull()>0 and wing.wire_index()>=0:
			engaged=wing.wire_index()
			pull=wing.wire_pull()
			guest=true
	home.model.set_wire(engaged,lift)
	cable_geo.clear_surfaces()
	if engaged<0: return
	var center:Vector3=home.pos+Vector3(0,Flight.WIRE_Y,Flight.WIRES[engaged])
	var tip:Vector3=center.lerp(wing.wire_tip() if guest else f.p+f.hook_eye(),pull)
	# The pendant passes transversely through the throat. Turn it out
	# toward the two deck sheaves only after it clears both cheeks.
	for side:float in [-1,1]:
		var outward:=Vector3.RIGHT*side
		var base:Vector3=center+outward*Flight.PURCHASE_X
		var shoulder:Vector3=tip+outward*0.095
		var incoming:Vector3=(shoulder-base).normalized()
		var elbow:Vector3=(incoming-outward).normalized()
		var points:=[base,shoulder,tip]
		var tangents:=[incoming,elbow,-outward]
		cable_geo.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,cable_mat)
		# Two tube sections in one strip, sharing the elbow ring. Repeat
		# two vertices between runs so no diagonal spans the tubular bore.
		for segment in 2:
			for i in 9:
				var angle:=TAU*i/8.0
				for j in range(segment,segment+2):
					var axis:Vector3=tangents[j]
					var lateral:=axis.cross(Vector3.UP).normalized()
					var normal:=lateral*cos(angle)+lateral.cross(axis)*sin(angle)
					var point:Vector3=points[j]+normal*Flight.WIRE_RADIUS
					cable_geo.surface_set_normal(normal)
					cable_geo.surface_add_vertex(point)
					if j==1 and ((segment==0 and i==8) or (segment==1 and i==0)):
						cable_geo.surface_add_vertex(point)
		cable_geo.surface_end()

func _process(d:float):
	if sim_only: return
	if mode=="hangar": menu_time+=d
	if mode in ["flying","hangar","crash"]:
		look(d)
		sky.tick(t if mode!="hangar" else menu_time,cam.position)
	sound.field(self,d)
	ambience.step(self,d)
	sound.motor(f.rpm,mode=="flying" and f.state not in ["service","queued","dead"] and f.hp.engine>0 and f.fuel>0)
	ui.queue_redraw()

# Transport the external camera's horizon with the flight path. At the
# vertical the compass flips by 180 degrees, but the view must not. The
# aircraft can roll independently. Restore the horizon gently on rollout.
func _camera_level(d:float)->Basis:
	var level:=Basis(Vector3.UP,-f.heading)*Basis(Vector3.RIGHT,f.pitch)
	var fresh_lesson:bool=d<=0 and school.active and f.track.is_equal_approx(Basis.IDENTITY)
	if f.state!="air" or (not f.manual_flight and not _level_return) or fresh_lesson:
		_level_return=false
		_chase_level=level
		return level
	var path:Basis=f.track if f.manual_flight else level
	_chase_level=(Basis(Quaternion(_chase_level.z,path.z))*_chase_level).orthonormalized()
	var angle:=_chase_level.y.signed_angle_to(level.y,path.z)
	var weight:=smoothstep(0.42,0.85,path.y.y) if f.manual_flight else 1.0
	var limit:=1.45*d*weight
	_chase_level*=Basis(Vector3.BACK,clampf(angle*(1.0-exp(-4.5*d*weight)),-limit,limit))
	_level_return=f.manual_flight or absf(angle)>0.0001
	return _chase_level

func look(d:float):
	# Keep the local aircraft stationary in the sun's shadow-texel grid.
	# The plane, camera and ship share one translation. Their local coordinates
	# still describe the simulation, including the ship's motion over the sea.
	var origin:=Vector3(-f.p.x,0,-f.p.z)
	if position!=origin: position=origin
	if mode=="crash":
		cockpit.sight.sleep()
		crash.look(d)
		return
	cockpit.visible = (view==1 and not rear and mode!="hangar")
	cockpit.sight.visible = not school.active
	cam.near=0.12 if cockpit.visible else 0.32
	if not cockpit.visible or school.active: cockpit.sight.sleep()
	if cockpit.visible:
		var local_up:Vector3=f.body.transposed()*Vector3.UP if f.manual_flight else Vector3.ZERO
		cockpit.update_gauges(f.speed,f.p.y,f.power,f.bank,f.heading,f.vel.y,local_up)
	if mode=="hangar":
		var phase:=sin(menu_time*0.22)
		cam.fov=37
		cam.position=f.p+Vector3(12.4+phase*0.55,4.15+0.32*phase,-13.85+phase*0.45)
		cam.look_at(to_global(f.p+Vector3(4.95,0.53,0)))
		return
	aircraft.visible=(view!=1 or rear) and f.state not in ["queued","dead"]
	# Let the boom trail a curved path, without delaying the pilot's sight,
	# changing the aircraft transform or carrying drift into other views.
	if d<=0 or f.state!="air" or view==1 or rear or zoom:
		_chase_lag=0.0
	elif f.manual_flight:
		_chase_lag*=exp(-4.0*d)
	else:
		var lag:=wrapf(chase_heading-f.heading,-PI,PI)*exp(-4.0*d)
		_chase_lag=clampf(lag,-0.07,0.07)
	chase_heading=f.heading+_chase_lag
	var orient:=_camera_level(d)
	var place:Vector3
	var dest:Vector3
	var up:Vector3
	var fov:=55.0
	if rear:
		place=f.p+orient*Vector3(0,4.4,-17.8)
		dest=f.p+orient*Vector3(0,1.6,3)
		up=orient.y
	elif view==1:
		# Move the eye up to the instrument. The panel remains fixed
		# to the airframe even though its parent is the pilot camera.
		var eye_shift:=0.061 if zoom else 0.0
		cockpit.position=Vector3(0,0,eye_shift)
		place=f.p+f.body*Vector3(0,0.94,-1.3-eye_shift)
		dest=place-f.body.z*75
		up=f.body.y
		fov=65
	else:
		var far_cam:=view==2
		# Use the lateral component of the wing normal, which goes
		# smoothly back through zero inverted and after a full roll.
		var lean:float=f.bank
		if f.manual_flight or _level_return:
			var wing_up:Vector3=f.track.y if f.manual_flight else f.body.y
			lean=asin(clampf(orient.x.dot(wing_up),-0.94,0.94))
		var follow:=orient*Basis(Vector3.BACK,-lean*0.25)
		var boom:=Basis(Vector3.UP,f.heading-chase_heading)*follow
		place=f.p+boom*(Vector3(0,8.7,28) if far_cam else Vector3(0,5.35,16.2))
		dest=f.p+follow*Vector3(0,2.45,-8.0)
		up=follow.y
		if zoom:
			place=f.p+follow*Vector3(0,4.1,10.9)
			dest=f.p-f.body.z*420
	if zoom: fov=35 if cockpit.visible and cockpit.sight.selected(self)==2 else 27
	cam.fov=lerpf(cam.fov,fov,minf(1,d*11)) if d>0 else fov
	cam.position=place
	cam.position.y=maxf(cam.position.y,1.1)
	if absf(place.x-home.pos.x)<18 and absf(place.z-home.pos.z)<128: cam.position.y=maxf(16.8,cam.position.y)
	if land!=null:
		cam.position.y=maxf(cam.position.y,land.terrain.height_at(cam.position)+1.2)
	if cockpit.visible:
		# Terrain clearance can move the eye, never the gun axis.
		cam.basis=f.body
	else:
		if (dest-cam.position).cross(up).length_squared()<0.000001:
			dest=cam.position+(dest-place)
		cam.look_at(to_global(dest),up)
	if cockpit.visible and not school.active: cockpit.update_sight(self)
