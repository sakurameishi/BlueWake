extends SceneTree
const Game=preload("res://game.gd")
const Plan=preload("res://sandbox_plan.gd")
const Wire=preload("res://net_protocol.gd")
const Ground=preload("res://sandbox_ground.gd")
const Stations=preload("res://tank_guns.gd")
const Armor=preload("res://armor.gd")
const DT:=1./60.
const MASKED:=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
var checks:=0
var failures:=0
var g

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func scope():
	var button:=InputEventMouseButton.new()
	button.button_index=MOUSE_BUTTON_RIGHT
	button.pressed=true
	g.armor.event(button)
	g.look(0)

func tap(code:Key):
	var key:=InputEventKey.new()
	key.keycode=code
	key.pressed=true
	g.armor.event(key)
	g.look(0)

func trigger(pressed:bool):
	var button:=InputEventMouseButton.new()
	button.button_index=MOUSE_BUTTON_LEFT
	button.pressed=pressed
	Input.parse_input_event(button)
	Input.flush_buffered_events()
	g.armor.event(button)

func inspect_tracer(s:Dictionary,st:Dictionary):
	var pos:Vector3=s.pos
	var vel:Vector3=s.v
	for zoom in [false,true]:
		g.armor.magnify=zoom
		g.look(0)
		var cam:Camera3D=g.cam
		var depth:float=(pos-cam.position).dot(st.dir)
		var pixels:float=405./tan(deg_to_rad(cam.fov)/2)
		var size:Vector3=s.model.scale
		check(cam.position.distance_to(st.muzzle)<.1 and (-cam.basis.z).dot(st.dir)>.99999,"station origin and axis")
		check(depth>0 and size.x*.126*pixels/depth<=1.01 and size.z*8.4<depth*.061,"projected tracer radius and length")
		check(s.pos==pos and s.v==vel and s.model.visible,"live round unaffected")
		check((-s.model.basis.z).normalized().dot(vel.normalized())>.99999,"aligned trail")

func campaign():
	g.bay.open("seelow")
	g.bay.select(g.bay.options.find("t3485"))
	g.bay.launch()
	var v=g.armor
	var u=v.u
	var shadow:int=u.gun.cast_shadow
	var stock:Dictionary=v.store.duplicate()
	check(u.vehicle=="t3485" and stock.ap==34 and stock.he==22,"reported T-34-85 loadout")
	scope()
	check(v.scope and v.gun_mode==0 and shadow!=MASKED and u.gun.cast_shadow==shadow,"main optic")
	v._inputs(DT)
	trigger(true)
	tap(KEY_G)
	v._inputs(DT)
	check(g.guns_safe and v.release_needed and g.war.shots.is_empty(),"held trigger across G stays locked with feedback")
	trigger(false)
	v._inputs(DT)
	check(not g.guns_safe and not v.release_needed,"release clears interlock")
	v.aim(DT)
	v.observe()
	g.look(0)
	var st:Dictionary=v.selected_station()
	check(st.key=="coax" and u.gun.cast_shadow==MASKED,"coaxial optic excludes own main barrel before firing")
	check((u.barrel()-g.cam.position).dot(st.dir)>2 and u.gun.visible,"long main tube retained physically")
	var rounds:int=st.ammo
	check(v.shoot("mg") and g.war.shots.size()==1,"one MG round")
	if not g.war.shots.is_empty():
		var s:Dictionary=g.war.shots[0]
		check(st.ammo==rounds-1 and stock.ap==v.store.ap and stock.he==v.store.he and u.reload==0,"no shell consumed")
		check(s.pos.distance_to(st.muzzle)<.01 and s.ballistic.ammo_type=="mg" and s.ballistic.mount=="coax","real MG projectile")
		check(not g.war.advance(s,DT),"in flight")
		inspect_tracer(s,st)
		s.model.queue_free()
		g.war.shots.clear()
	g.open_chart()
	check(u.gun.cast_shadow==shadow,"chart inspection sees cannon")
	g.close_chart()
	g.look(0)
	check(u.gun.cast_shadow==MASKED,"same optic on return")
	tap(KEY_G)
	check(v.selected_station().key=="bow" and u.gun.cast_shadow==MASKED,"bow station")
	tap(KEY_G)
	check(v.gun_mode==0 and u.gun.cast_shadow==shadow,"return to main gun")
	tap(KEY_G)
	scope()
	check(not v.scope and u.gun.cast_shadow==shadow,"exit optic restores barrel")
	scope()
	u.dead=true
	g.look(0)
	check(not v.scope and u.gun.cast_shadow==shadow,"external wreck view")

func campaign_range():
	var v=g.armor
	var l=v.l
	var field=g.fields[0]
	for other in l.units:other.dead=true
	for id in Stations.ROSTER:
		g.japanese=not Armor.TYPES[id].us
		v.deploy(id)
		var u=v.u
		u.pos=field.world(Vector3(0,0,95))
		u.heading=field.heading
		u.pose(l.terrain,0)
		l._index_units()
		v._sync()
		v.yaw=u.heading
		v.pitch=0
		for i in 60:v.aim(DT)
		scope()
		for i in v.guns.stations.size()+1:
			tap(KEY_G)
			var st:Dictionary=v.selected_station()
			var main:=st.is_empty()
			var label:String=id+" "+st.get("key","main")
			var muzzle:Vector3=u.barrel() if main else st.muzzle
			var foe=l.spawn("rifle",not u.us,muzzle+v.sight_axis()*52.,0.)
			for j in 24:
				muzzle=u.barrel() if main else st.muzzle
				v._point_sight(muzzle.direction_to(foe.aim_point()))
				v.aim(DT)
			v.observe()
			g.look(0)
			trigger(true)
			if i%2==0:trigger(false)
			v._inputs(DT)
			if i%2:trigger(false)
			check(v.scope and g.war.shots.size()==1,label+" scope and trigger")
			if not g.war.shots.is_empty():
				var s:Dictionary=g.war.shots[0]
				var start:Vector3=s.pos
				check(s.ballistic.ammo_type==("ap" if main else "mg") and start.distance_to(muzzle)<.01,label+" real muzzle")
				g.war.step(DT)
				check(not g.war.shots.is_empty() and s.travel>8 and s.model.visible,label+" flies beyond shooter")
				for j in 10:g.war.step(DT)
				check(s.travel>48 and s.travel<55 and foe.dead and not u.dead,label+" hits standing target at 52m")
				for shot in g.war.shots:shot.model.queue_free()
				g.war.shots.clear()
			foe.dead=true
		scope()
		u.dead=true
	g.japanese=false

func long_range():
	var v=g.armor
	var field=g.fields[0]
	v.deploy("t3485")
	v.u.pos=field.world(Vector3(0,0,420))
	v.u.heading=field.heading
	v.yaw=field.heading
	v.pitch=0
	v.kick=0
	v.l._index_units()
	for i in 80:v._inputs(DT)
	scope()
	tap(KEY_G)
	trigger(true)
	trigger(false)
	v._inputs(DT)
	check(v.scope and g.war.shots.size()==1,"coaxial quick click in same frame as G")
	if g.war.shots.is_empty():return
	var s:Dictionary=g.war.shots[0]
	var st:Dictionary=v.selected_station()
	var start:Vector3=s.pos
	check(absf(s.v.length()-840.)<.01 and absf(s.v.y)<.01,"T-34-85 level muzzle velocity")
	for i in 48:
		g.war.step(DT)
		if g.war.shots.is_empty():break
		if i==0:
			g.look(0)
			var px:Vector2=g.cam.unproject_position(s.model.global_position)
			check(absf(s.travel-14)<.02 and absf(px.x-720)>2,"first tracer visible beside reticle")
		if i==30:
			check(s.travel>433 and s.pos.y>start.y-1.4,"434m airborne")
	check(g.war.shots.is_empty() and s.travel>530 and s.travel<555,"real gravity on level range")
	v.pitch=-.02
	for i in 24:v._inputs(DT)
	v.observe()
	var point:Vector3=st.muzzle+st.dir*v.range_m
	tap(KEY_G)
	for i in 24:v._inputs(DT)
	v.observe()
	var bow:Dictionary=v.selected_station()
	check(bow.key=="bow" and point.distance_to(bow.muzzle+bow.dir*v.range_m)<.4,"lower bow gun re-aims at same patch of road")
	trigger(true)
	v._inputs(DT)
	trigger(false)
	check(g.war.shots.size()==1,"bow gun launches")
	if not g.war.shots.is_empty():
		s=g.war.shots[0]
		for i in 12:g.war.step(DT)
		check(g.war.shots.is_empty() and s.travel>90 and s.travel<110,"bow round clears near road and lands near original aim")

func sandbox(team:int):
	var net=g.online
	var plan:=Plan.defaults()
	Plan.change_mode(plan,"free")
	plan.map="okinawa"
	for t in plan.teams:
		for k in ["fighter","bomber","battleship","cruiser","destroyer","rifle","tank","aa"]:t[k]=0
	net.solo(plan,team)
	g.bay.select(1)
	g.bay.launch()
	for i in 12:net.tick(DT,0,0,0,0,false,false,false,false)
	check(g.armor!=null and g.armor.u.vehicle==("sherman" if team==0 else "chi_ha"),"sandbox driver")
	if g.armor==null:return
	var v=g.armor
	var room=net.solo_room
	var sim=room.ground
	var car=sim.drivers[net.link.slot]
	var motor=car.motor
	var combat=room.combat
	car.pos=sim.fields[0].center
	car.heading=sim.fields[0].heading
	motor.base=car.pos
	v.yaw=car.heading
	v.pitch=0
	for i in 54:net.tick(DT,0,0,0,0,false,false,false,false)
	scope()
	tap(KEY_G)
	var st:Dictionary=g.armor.selected_station()
	check(st.key==("coax" if team==0 else "bow") and g.armor.u.gun.cast_shadow==MASKED,"network driver masks only local tube")
	var at:Vector3=st.muzzle+st.dir*4
	net._shots([[77,team,"gun",Wire.xyz(at),Wire.xyz(st.dir*st.velocity)]])
	var s:Dictionary=net.traces[77]
	s.model.position=s.pos
	inspect_tracer(s,st)
	for i in v.guns.stations.size()+1:
		if i:tap(KEY_G)
		var station:Dictionary=v.selected_station()
		var main:=station.is_empty()
		var label:String=car.vehicle+" net "+station.get("key","main")
		var muzzle:Vector3=v.u.barrel() if main else station.muzzle
		var foe:=Ground.Unit.new()
		foe.index=sim.units.size()
		foe.kind=0
		foe.team=1-team
		foe.pos=muzzle+v.sight_axis()*52.
		foe.pos.y=sim.height(foe.pos)
		for j in 36:
			muzzle=v.u.barrel() if main else station.muzzle
			v._point_sight(muzzle.direction_to(sim._eye(foe)))
			net.tick(DT,0,0,0,0,false,false,false,false)
		g.look(0)
		trigger(true)
		trigger(false)
		net.tx=0
		net._drive_input(DT)
		motor.tick(sim,car,DT,combat)
		check(v.scope and combat._live.size()==1,label+" scope and trigger")
		if combat._live.is_empty():continue
		var shot:Dictionary=combat._live[0]
		check(shot.ammo_type==("ap" if main else "mg") and shot.pos.distance_to(muzzle)<.13,label+" actual muzzle")
		sim.units.append(foe)
		sim._index()
		check(not combat._advance(shot,DT,room.players) and shot.pos.distance_to(shot.origin)>8,label+" leaves shooter")
		for j in 10:
			if combat._advance(shot,DT,room.players):break
		check(foe.hp<=0 and car.hp>0 and shot.pos.distance_to(shot.origin)>=49,label+" hits target at 52m")
		sim.units.pop_back()
		sim._index()
		combat._live.clear()
		net.tx=0
		net._drive_input(DT)
	scope()
	check(g.armor.u.gun.cast_shadow!=MASKED,"network exterior")
	net.leave()

func run():
	seed(194504)
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	campaign()
	campaign_range()
	long_range()
	g.restart(false,true)
	await process_frame
	sandbox(0)
	await process_frame
	sandbox(1)
	g.queue_free()
	await process_frame
	print("SCOPE FIRE ",checks-failures," / ",checks)
	quit(int(failures>0))
