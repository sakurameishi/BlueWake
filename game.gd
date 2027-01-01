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
var east_air
const EastBase=preload("res://east_base.gd")
var bay
var armor
var field
var fields:=[]
var carrier_only:=false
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
var hangar
var editor
var school
var pointer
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
var ammo_max:=Flight.FULL.duplicate()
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
var rules=preload("res://battle_rules.gd").new()
var sortie_limit:int:
	get:return rules.campaign(japanese)
var reserves:=2
var replacements:=0
var support_ordered := false
var practice := false
var combat := false
var guidance := false
var approach
var navigate := false
var zoom := false
var view := 0
var chase_heading := 0.0
var _chase_lag := 0.0
var _chase_level := Basis.IDENTITY
var _level_return := false
var online
var sim_only := false
var benchmark
var frames := 0
var t := 0.0
var menu_time := 0.0
var seconds := 0.0
var smoke_t := 0.0
var low_spec := false
var high_spec := false
const DISPLAY_FILE := "user://display.cfg"
var rear := false
var show_info := true
var keys
var drive
var hints
var headless := DisplayServer.get_name()=="headless"
var cable_mesh:MeshInstance3D
var cable_geo:ImmediateMesh
var cable_mat:StandardMaterial3D

func quality_level()->int:
	return 0 if low_spec else (2 if high_spec else 1)

func quality_name()->String:
	return ["轻量","标准","高"][quality_level()]

func _read_quality(path:=DISPLAY_FILE)->int:
	var profile:=ConfigFile.new()
	if profile.load(path)!=OK:return 1
	var saved=profile.get_value("graphics","quality",1)
	return saved if saved is int and saved>=0 and saved<=2 else 1

func _save_quality(path:=DISPLAY_FILE)->Error:
	var profile:=ConfigFile.new()
	profile.set_value("graphics","quality",quality_level())
	return profile.save(path)

func set_quality(level:int,save:=true):
	low_spec=level<=0
	high_spec=level>=2
	var viewport:=get_viewport()
	viewport.msaa_3d=Viewport.MSAA_DISABLED if low_spec else (Viewport.MSAA_4X if high_spec else Viewport.MSAA_2X)
	viewport.anisotropic_filtering_level=Viewport.ANISOTROPY_16X if high_spec else Viewport.ANISOTROPY_4X
	RenderingServer.directional_shadow_atlas_set_size(4096 if high_spec else 2048,false)
	sky.reset_budget()
	_apply_quality()
	if is_instance_valid(aircraft):aircraft.stabilize_player_shading(high_spec)
	if save and not headless and _save_quality()!=OK:
		push_warning("无法保存画质设置，本次切换仍有效。")

func _apply_quality():
	sky.quality(quality_level(),mode=="hangar" and not headless)
	if fx!=null:
		fx.economy=sky.economy
		fx.quality(high_spec)

func _ready():
	approach=preload("res://approach.gd").new(self)
	seed(194503)
	hints=preload("res://hint_policy.gd").new(self)
	drive=preload("res://direct_flight.gd").new(self)
	keys=preload("res://bindings.gd").new(self)
	controls=Controls.new(self)
	pilot=Pilot.new(self)
	bay=preload("res://vehicle_bay.gd").new(self)
	hangar=preload("res://hangar.gd").new(self)
	benchmark=preload("res://field_benchmark.gd").new(self)
	editor=preload("res://sandbox_editor.gd").new(self)
	school=preload("res://acro_school.gd").new(self)
	pointer=preload("res://pointer_roll.gd").new(self)
	if not headless:
		var cfg:=ConfigFile.new()
		if cfg.load("user://flight_records.cfg")==OK:
			for code in ["strike","defend","escort","recon","training","fleet","jp_fleet","jp_strike","jp_defend","jp_escort","jp_recon","jp_training","iwo","jp_iwo","okinawa","jp_okinawa","su_seelow","de_seelow","su_berlin","de_berlin"]:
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
	if not headless:set_quality(_read_quality(),false)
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

func landing_base():
	# The moving carrier remains headquarters even when we are flying
	# circuits from an island. Only wheel and approach references change.
	return field if field!=null and f.runway else home

# A chosen field stays locked through final, rollout and the service blackout.
# Flying onto a particular final has precedence over a closer parallel field.
func select_base():
	if ops.id in Ops.EAST:return
	if f.state!="air" or guidance or approach.armed:return
	if not navigate:carrier_only=false
	var closest:float=INF
	var best:float=INF
	var destination
	var nearby
	for base in fields:
		var q:Vector3=base.local(f.p)
		var dist:=q.length()
		if dist<closest:
			closest=dist
			nearby=base
		if carrier_only or not base.usable() or dist>base.CLEARANCE:continue
		var aligned:=absf(q.x)<270 and absf(wrapf(f.heading-base.heading,-PI,PI))<0.58
		var score:=dist
		if absf(q.x)<base.half_width and absf(q.z)<base.half_length:score-=6000
		elif aligned and q.z>base.half_length-210 and q.z<base.half_length+2000:score-=4000
		if score<best and score<f.p.distance_to(home.pos):
			best=score
			destination=base
	field=destination if destination!=null else nearby
	f.use_strip(destination)

func airbase_for(friendly:bool):
	var base
	var best:float=INF
	var front:Vector3=land.zones[mini(land.phase,land.zones.size()-1)]
	for candidate in fields:
		if not candidate.cleared(friendly):continue
		var distance:float=candidate.center.distance_squared_to(front)
		if distance<best:
			base=candidate
			best=distance
	return base

func record_id(id:String)->String:
	if id in Ops.EAST:return ("de_" if japanese else "su_")+id
	return "jp_"+id if japanese else id

func flip_side():
	if mode=="hangar":hangar.toggle_side()

# A fresh airframe generates all its meshes synchronously. Do it while the
# mission loads, without creating a contact, advancing the AI or rolling RNG.
func prime_aircraft(side:bool, design:=0):
	if Frame.ready_for_launch(side,design):return
	var template=Frame.new()
	template.build("player",side,design)
	template.free()

func restart(drill:bool,menu:=false,sortie:="strike"):
	bay.close()
	armor=null
	approach.reset()
	pilot.close_aim()
	pointer.reset()
	drive.reset(not keys.classic and not drill and not menu)
	if not menu and not benchmark.active:hints.begin(drill)
	school.active=false
	school.demo.playing=false
	_level_return=false
	_chase_lag=0.0
	sound.reset_scene()
	ambience.reset()
	if world!=null: world.free()
	field=null
	fields.clear()
	carrier_only=false
	land=null
	east_air=null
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
	cockpit.sight.gun=not menu
	fleet = Surface.new(self) if sortie=="fleet" and not drill else null
	fx=Effects.new()
	world.add_child(fx)
	t=0
	frames=0
	seconds=0
	mode="hangar" if menu else "flying"
	if menu:hangar.reset()
	sky.reset_budget()
	hangar.display.scene(menu)
	practice=drill
	reserves=0 if practice else sortie_limit-1
	replacements=0
	support_ordered=false
	combat=false
	guidance=false
	navigate=drill
	zoom=false
	view=0
	rear=false
	sky.landscape(ops.id)
	_apply_quality()
	if ops.id in Ops.EAST:
		home=null
		flagship=null
		f=Flight.new()
		f.tips=hints
		f.japanese=japanese
		f.state="ground"
		aircraft=null
		land=IslandOps.new()
		world.add_child(land)
		chart=preload("res://ground_chart.gd").new(self)
		ops.deploy()
		for side in 2:
			fields.append(EastBase.field(self,side))
			EastBase.build(land,side)
			for design in 2:
				if Frame.ready_for_launch(bool(side),design,true):continue
				var demo=Frame.new()
				demo.east=true
				demo.build("player",bool(side),design)
				demo.free()
		home=fields[int(japanese)]
		field=home
		east_air=preload("res://east_air.gd").new(self)
		selected=land
		capture()
		return
	home=add_ship("carrier",true,Vector3.ZERO,0)
	flagship=null
	f=Flight.new()
	f.tips=hints
	f.japanese=japanese
	if online!=null and online.active: online.prepare()
	f.respot(home,drill)
	ammo_max=f.ammo.duplicate()
	if ops.id in Ops.LAND:
		land=IslandOps.new()
		world.add_child(land)
		chart=preload("res://ground_chart.gd").new(self)
		apply_loadout()
	if online!=null and online.active:
		online.build_scene()
	else:
		ops.deploy()
		if land!=null:
			for spec in preload("res://theatre.gd").fields(land.code):
				fields.append(preload("res://island_airfield.gd").new(self,spec))
			field=fields[0]
		selected=ops.recommended()
	if drill:
		f.p += Vector3(44,12,0)
		f.hook=0
		f.hook_cmd=0
		f.notify("训练  /  "+hints.prefix("ils")+"自动着陆，或手动放钩向左修正",8)
	aircraft=Frame.new()
	world.add_child(aircraft)
	aircraft.build("player",japanese)
	if not drill and not menu and (online==null or not online.active):
		prime_aircraft(not japanese)
		for design in range(1,Flight.VARIANTS.size()):prime_aircraft(japanese,design)
	aircraft.stabilize_player_shading(high_spec)
	if menu:hangar.display.deck()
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

func eastern_flight(design:int):
	# The active runway is reserved before the AI can ask for a slot.
	field=home
	east_air.reserve()
	land.driver=null
	f.variant=design
	f.east=true
	f.use_strip(field)
	f.respot(field)
	loadout=0
	apply_loadout()
	aircraft=replace_model(null,japanese,design)
	aircraft.stabilize_player_shading(high_spec)
	sync_model()
	look(0)
	ops.radio(field.label+"  /  "+EastBase.NAMES[int(japanese)][design]+" 待命，航程已压缩。")

func add_ship(k:String,ally:bool,pos:Vector3,angle:float):
	var m=Marine.new()
	world.add_child(m)
	var ship=Ship.new()
	ship.setup(m,k,ally,pos,angle,japanese)
	ships.append(ship)
	return ship

func new_enemy(k:String,pos:Vector3,yaw:float,side:float,from_deck:=false):
	# In a long island campaign do not retain a new scene for every
	# replacement. Keep live targets and their stable contact slots intact.
	var slot:=-1
	if land!=null:
		for i in planes.size():
			var old=planes[i]
			if not old.gone or old==selected or old.deck_launch!=from_deck:continue
			if (not from_deck or land.east) and old.kind!=k:continue
			slot=i
			break
	var m
	if slot>=0:
		m=planes[slot].model
		m.visible=true
		for a in allies:
			if a.intercept_id==slot:a.intercept_id=-1
	else:
		m=Frame.new()
		m.east=ops.id in Ops.EAST
		world.add_child(m)
	var enemy=Enemy.new()
	enemy.pose_phase=(slot if slot>=0 else planes.size())%3
	enemy.setup(m,k,pos,yaw,side,japanese,from_deck,slot>=0)
	if slot>=0:planes[slot]=enemy
	else:planes.append(enemy)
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
	if armor!=null:armor.show_barrel()
	approach.clear_confirmation()
	pilot.close_aim()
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
		support_ordered=true
		if not sound.muted: ambience.command_pending=true
	return accepted

func airfield_rules()->bool:
	return online!=null and online.active and online.link.kind=="air"

func apply_loadout():
	cockpit.sight.gun=true
	f.ammo=EastBase.stores(japanese,f.variant,loadout) if ops.id in Ops.EAST else Flight.stores(f.variant,loadout,land!=null,airfield_rules())
	war.weapon="rocket"
	if f.ammo.torpedo>0 and (f.variant==2 or loadout==2):war.weapon="torpedo"
	elif f.ammo.bomb>0 and (f.variant!=0 or loadout==2):war.weapon="bomb"
	ammo_max=f.ammo.duplicate()
	war.heat=0.0
	war.overheated=false

func loadout_name()->String:
	if ops.id in Ops.EAST:return EastBase.equipment(japanese,f.variant,loadout)
	return Flight.store_name(f.variant,loadout,land!=null,airfield_rules())

func replace_model(old,side:bool,type:int):
	var craft=Frame.new()
	craft.east=ops.id in Ops.EAST
	world.add_child(craft)
	craft.build("player",side,type)
	if is_instance_valid(old):
		craft.transform=old.transform
		craft.visible=old.visible
		var flash=old.get_node_or_null("MuzzleFlash")
		if flash!=null:war._flashes.erase(flash)
		old.hide()
		old.queue_free()
	return craft

func set_airframe(type:int):
	if f.variant==type and aircraft.variant==type:return
	f.variant=type
	aircraft=replace_model(aircraft,japanese,type)
	aircraft.stabilize_player_shading(high_spec)

func change_airframe(type:=-1):
	if practice or armor!=null or school.active:return
	if f.state!="deck" or not f.brakes or f.ground_v>0.1:
		f.notify("仅限起飞位停稳、拉起轮刹时换机")
		return
	if field!=null and f.runway and not field.usable():
		f.notify("机场无法换机  /  "+field.status())
		return
	var limit:=2 if ops.id in Ops.EAST else Flight.VARIANTS.size()
	if type<0:type=(int(f.variant)+1)%limit
	if type>=limit:return
	set_airframe(type)
	loadout=1 if airfield_rules() else 0
	apply_loadout()
	if online!=null and online.active:online.configuration_changed()
	sync_model()
	f.notify((EastBase.NAMES[int(japanese)][type] if ops.id in Ops.EAST else Flight.VARIANTS[type])+"   /   "+loadout_name(),2.6)

func change_loadout():
	if ops.id in Ops.EAST and f.variant==0:
		f.notify("截击机仅装机枪和机炮")
		return
	if practice: return
	if field!=null and f.runway and not field.usable():
		f.notify("机场无法补给  /  "+field.status(),3)
		return
	if f.state!="deck" or not f.brakes or f.ground_v>0.1:
		f.notify("只可在起飞位停稳并拉起轮刹后更换挂载。")
		return
	loadout=(loadout+1)%3
	apply_loadout()
	if online!=null and online.active:online.configuration_changed()
	f.notify("挂载  /  "+loadout_name())
	sync_model()

func pick(delta:=1):
	var choices := []
	if land!=null and not ops.done: choices.append(land)
	for enemy in planes:
		if ops.visible_target(enemy): choices.append(enemy)
	for ship in ships:
		if not f.runway and not ship.friendly and ops.visible_target(ship): choices.append(ship)
	if choices.is_empty():
		selected=home
		navigate=ops.done or practice or ops.contact
		return
	selected=choices[posmod(choices.find(selected)+delta,choices.size())]
	navigate=false

func _notification(what):
	if mode=="benchmark" and what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_FOCUS_IN]:
		benchmark.focused=what==NOTIFICATION_APPLICATION_FOCUS_IN
		benchmark.previous=0
		return
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and mode=="flying" and not headless:
		approach.clear_confirmation()
		if online!=null and online.active:
			guns_safe=true
			return
		pause_game()

func pause_game():
	approach.clear_confirmation()
	pilot.close_aim()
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
	approach.clear_confirmation()
	pilot.close_aim()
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
	var device:Vector2=keys*controls.key_gain+stick*controls.pad_gain
	return (device*Vector2(controls.roll_gain,controls.pitch_gain)).clampf(-1.6,1.6)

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
	pilot.close_aim()
	pilot.cursor=0
	mode=next
	if next=="reserve" and land!=null and (online==null or not online.active):bay.open(ops.id,true)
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
	_debrief("reserve" if reserves!=0 and not f.mission_failed else "lost")

func replace_aircraft():
	approach.reset()
	pointer.reset()
	if mode!="reserve" or reserves==0 or (ops.id not in Ops.EAST and not home.usable()) or f.mission_failed: return
	if reserves>0:reserves-=1
	replacements+=1
	if ops.id in Ops.EAST:
		land.driver=null
		armor=null
		f.reason=""
		drive.reset(not keys.classic)
		sound.reset_scene()
		ambience.reset()
		crash=Aftermath.new(self)
		if is_instance_valid(aircraft):
			aircraft.hide()
			aircraft.queue_free()
			aircraft=null
		f.use_strip()
		f.state="ground"
		view=0
		zoom=false
		rear=false
		guidance=false
		navigate=false
		war.cooldown=0
		war.heavy_cd=0
		war.hit_time=0
		resume_game()
		return
	if armor!=null:
		land.driver=null
		armor=null
		aircraft.visible=true
	drive.reset(not keys.classic)
	# Keep the pilot object (AI targets refer to it), battle clocks, ordnance,
	# unit damage, existing wrecks, capture progress and all combat credits.
	sound.reset_scene()
	ambience.reset()
	crash=Aftermath.new(self)
	if field!=null:
		carrier_only=false
		f.use_strip()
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
	f.notify("替补机已就位"+("  /  "+hints.prefix("brake")+"松开轮刹，"+hints.prefix("throttle_up")+"加油门起飞" if hints.visible else ""),5)
	ops.radio("飞行甲板  /  "+("最后一架，注意安全。" if reserves==0 else ("战斗继续，不限出击次数。" if reserves<0 else "战斗继续，剩余备用 %d 架。"%reserves)))

func _finish_service():
	approach.reset()
	pointer.reset()
	drive.reset(not keys.classic)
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
	f.notify("新机就位  /  满油满弹"+("  ·  "+hints.prefix("brake")+"松开轮刹" if hints.visible else ""),4)

func _resolve_sortie(old:Vector3,d:float,contact:Array):
	if f.state in ["dead","parked","service"]:pilot.close_aim()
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
		if f.state=="parked" and f.begin_service(landing_base()):
			guidance=false
			guns_safe=true
		return
	if ops.id in Ops.EAST or f.state=="parked" or (f.state=="deck" and f.brakes and f.ground_v<0.05):
		ops.grade(f.state=="parked")
		_debrief("clear")
	elif ops.stars==0:
		ops.grade()
		_debrief("victory")

func choose(i:int):
	if mode=="bay":
		if i==0:bay.launch()
		elif i==1:bay.back()
		return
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
		if i in [13,14]:bay.open(Ops.EAST[i-13])
		elif i in [9,10]: bay.open(Ops.LAND[i-9])
		elif i==0: restart(false)
		elif i>=1 and i<Ops.IDS.size(): restart(false,false,Ops.IDS[i])
		elif i==5: restart(true)
		elif i==6: hangar.show_page(6)
	elif mode=="pause":
		if i==0: resume_game()
		elif i==1:
			if school.active:
				resume_game()
				school.retry()
			elif ops.stars>0: _debrief("clear")
			elif ops.id in Ops.LAND:bay.open(ops.id)
			else: restart(practice,false,ops.id)
		elif i==2: restart(false,true)
	elif mode=="victory":
		if i==0: _debrief("clear")
		elif i==1:
			pilot.cursor=0
			resume_game()
			f.notify("胜利已记录  /  自选返舰",4)
	elif mode=="reserve":
		if i==0: replace_aircraft()
		elif i==1: restart(false,true)
	elif mode in ["lost","clear"]:
		if i==0:
			if ops.id in Ops.LAND:bay.open(ops.id)
			else:restart(practice,false,ops.id)
		elif i==1: restart(false,true)

func _input(ev):
	if headless and sim_only:return
	if mode=="benchmark":
		benchmark.input(ev)
		return
	if mode=="bay":
		bay.event(ev)
		return
	if armor!=null and mode=="flying":
		if online!=null and online.active and online.leaving:
			pilot.event(ev)
			return
		armor.event(ev)
		return
	if mode=="controls":
		controls.handle(ev)
		return
	if mode=="sandbox":
		editor.event(ev)
		return
	if mode=="connect":
		online.lobby.route(ev)
		return
	pilot.event(ev)

func flight_key(key:int,token:int=KEY_L):
	if key==KEY_H and f.east:return
	if school.active:
		match key:
			KEY_ESCAPE:
				restart(false,true)
				hangar.show_page(hangar.TRAIN,12)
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
	if key in [KEY_V,KEY_C]:pilot.close_aim()
	if approach.carrier_active():
		# Standby still permits hand flying to the gate. Once captured,
		# inputs must not change the landing configuration or flight mode.
		if key==KEY_N or (guidance and key in [KEY_R,KEY_X,KEY_G,KEY_H,KEY_F,KEY_TAB]):
			return
	elif key==KEY_N and (approach.armed or guidance):
		approach.cancel()
	elif guidance and key in [KEY_R,KEY_X,KEY_G,KEY_H,KEY_F,KEY_TAB]:
		approach.cancel()
		if key==KEY_R and drive.active:return
	if key==KEY_R:
		drive.toggle()
		return
	if key==KEY_X and (pointer.active or drive.active):
		if drive.active:
			guidance=false
			f.stick=Vector2.ZERO
			drive.level()
		else:pointer.level()
		return
	if online!=null and online.active and online.command(key): return
	if key in [KEY_1,KEY_2] or (key==KEY_3 and land==null): cockpit.sight.gun=false
	match key:
		KEY_0: cockpit.sight.gun=true
		KEY_Y: cockpit.sight.switch_assist(self)
		KEY_BRACKETLEFT,KEY_BRACKETRIGHT: cockpit.sight.adjust(self,1 if key==KEY_BRACKETRIGHT else -1)
		KEY_ESCAPE,KEY_F1: pause_game()
		KEY_TAB: pick()
		KEY_O: open_chart()
		KEY_J: change_loadout()
		KEY_P: change_airframe()
		KEY_N:
			if field!=null and f.state=="air" and ops.id not in Ops.EAST:
				navigate=not navigate or f.runway
				carrier_only=navigate
				if navigate:f.use_strip()
			else:navigate=not navigate
			selected=home if navigate or practice else ops.recommended()
		KEY_V: view=(view+1)%3
		KEY_C: zoom=not zoom
		KEY_L: toggle_ils(token)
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

func toggle_ils(token:int=KEY_L):
	if field!=null:select_base()
	approach.toggle(Time.get_ticks_msec(),token)

func assist(d:float):
	approach.update(d)

func wave_off():
	approach.wave_off()

func _physics_process(d:float):
	if sim_only: return
	if mode=="benchmark":
		benchmark.tick(d)
		return
	if online!=null and (mode=="connect" or online.active): online.poll()
	if online!=null and online.active and (mode=="bay" or armor!=null):
		online.tick(d,0,0,0,0,false,false,false,false)
		return
	if mode=="crash":
		# Fast forward still integrates every collision at the normal physics rate.
		var times:=1
		if crash.impact_time<0: times=8 if crash.accelerating else (4 if f.p.y>380 or crash.age>9.0 else 1)
		for i in times:
			if mode!="crash": break
			simulate(d)
			if crash.impact_time>=0: break
	elif mode=="flying":
		if armor!=null:simulate(d)
		else:pilot.tick(d)

func airborne_allies()->int:
	var count:=0
	for a in allies:
		if a.gone or a.dead or a.staged or a.state in ["launch","rollout","wire","secure","tow"]: continue
		count+=1
	return count

func airborne_units(d:float):
	if not combat: return
	if east_air!=null:
		east_air.step(d)
		return
	raids.step(self,d)
	wing.step(d)
	for a in planes: a.update(d,self)

func simulate(d:float,throttle:=0.0,turn:=0.0,rudder:=0.0,dive:=0.0,boost:=false,braking:=false):
	frames+=1
	t+=d
	seconds+=d
	if armor!=null:
		armor.step(d)
		return
	if field!=null:
		for base in fields:base.step(d)
		select_base()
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
	if guidance or approach.armed:
		assist(d)
		if guidance:
			throttle=0
			turn=0
			rudder=0
			dive=0
			boost=false
			braking=approach.wheel_brake()
	if f.launches>0 and not practice and not combat:
		combat=true
		if ops.id not in Ops.EAST:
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
	f.step(d,landing_base(),throttle,turn,rudder,dive,boost,braking,guidance)
	if guidance or approach.armed:approach.after_step()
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
	if ops.id in Ops.EAST:return
	if f.runway and field==null: return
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
	if f.runway:
		lift=0
		pull=0
	var engaged:int=f.cable if pull>0.0 else -1
	var guest:=false
	if engaged<0 and not practice:
		lift=maxf(lift,wing.wire_lift())
		if wing.wire_pull()>0 and wing.wire_index()>=0:
			engaged=wing.wire_index()
			pull=wing.wire_pull()
			guest=true
	home.model.set_wire(engaged,lift)
	if cable_geo.get_surface_count()>0:cable_geo.clear_surfaces()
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
	if mode=="benchmark":
		benchmark.step(Time.get_ticks_usec())
		ui.queue_redraw()
		return
	if mode=="bay":bay.update(d)
	if mode=="hangar": menu_time+=d
	if mode in ["flying","hangar","crash"]:
		look(d)
		sky.tick(t if mode!="hangar" else menu_time,cam.position)
	sound.field(self,d)
	ambience.step(self,d)
	if armor!=null:
		sound.motor(armor.engine_rate(),mode=="flying" and armor.powered())
	else:sound.motor(f.rpm,mode=="flying" and f.state not in ["service","queued","dead"] and f.hp.engine>0 and f.fuel>0)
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
	if mode=="flying" and d>0.0 and DisplayServer.get_name()!="headless":
		sky.monitor(low_spec)
		fx.economy=sky.economy
	# Keep the local aircraft stationary in the sun's shadow-texel grid.
	# The plane, camera and ship share one translation. Their local coordinates
	# still describe the simulation, including the ship's motion over the sea.
	var origin:=Vector3(-f.p.x,0,-f.p.z)
	if position!=origin: position=origin
	if armor!=null:
		armor.look(d)
		return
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
		hangar.display.camera()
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
	if not f.runway and absf(place.x-home.pos.x)<18 and absf(place.z-home.pos.z)<128: cam.position.y=maxf(16.8,cam.position.y)
	if land!=null:
		cam.position.y=maxf(cam.position.y,land.terrain.height_at(cam.position)+1.2)
	elif online!=null and online.active and online.ground!=null:
		cam.position.y=maxf(cam.position.y,online.ground.terrain.height_at(cam.position)+1.2)
	if cockpit.visible:
		# Terrain clearance can move the eye, never the gun axis.
		cam.basis=f.body
	else:
		if (dest-cam.position).cross(up).length_squared()<0.000001:
			dest=cam.position+(dest-place)
		cam.look_at(to_global(dest),up)
	if cockpit.visible and not school.active: cockpit.update_sight(self)
