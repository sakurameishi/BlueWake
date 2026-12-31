extends SceneTree
const DT:=1.0/60
const Game=preload("res://game.gd")
const Wingman=preload("res://wingman.gd")
var g
var active
var count:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,why:String):
	count+=1
	if not ok:
		print("FAIL ",why)
		failed+=1

func control(us:bool):
	g.land.owners[active.index]=us
	g.land.control[active.index]=1.0 if us else 0.0
	active.step(DT)

func line_up():
	var f=g.f
	g.approach.reset()
	g.carrier_only=false
	g.navigate=false
	f.use_strip()
	f.respot(g.home)
	f.state="air"
	f.brakes=false
	f.p=active.pos+active.basis*Vector3(30,136,active.half_length+1297)
	f.heading=active.heading
	f.target_h=f.heading
	f.speed=67
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.vel=f.forward()*f.speed
	f.attitude()
	g.drive.reset(true)
	f.set_manual(true)
	g.select_base()

func arrive():
	line_up()
	var f=g.f
	var field=active
	check(f.runway and g.landing_base()==field and is_equal_approx(f.strip_heading,field.heading),"own approach")
	g.flight_key(KEY_N)
	check(not f.runway and g.navigate and g.landing_base()==g.home,"carrier override")
	g.flight_key(KEY_L)
	check(not f.runway and g.approach.armed and not g.guidance,"carrier director not confused with airfield")
	g.flight_key(KEY_N)
	check(g.approach.armed and not f.runway,"navigation cannot switch away from carrier standby")
	g.flight_key(KEY_L)
	g.flight_key(KEY_L)
	g.flight_key(KEY_N)
	g.flight_key(KEY_L)
	check(f.runway and g.guidance and f.hook_cmd==0 and f.gear_cmd==1,"automatic interception")
	check(g.approach.point().is_equal_approx(field.pos+field.basis*Vector3(0,136,field.half_length+1297)),"correct approach height")
	check(g.approach.bearing()==roundi(rad_to_deg(field.heading)) and absf(g.approach.heading_error())<0.001,"HUD follows runway heading")
	f.ammo.bomb=0
	f.hp.guns=0.67
	f.fuel=0.3
	var checked_brakes:=false
	var contact:=false
	var clear:=true
	for i in 3400:
		var old:Vector3=f.p
		field.step(DT)
		g.assist(DT)
		f.step(DT,g.landing_base(),0,0,0,0,false,g.approach.wheel_brake(),g.guidance)
		g.approach.after_step()
		if f.state=="air" and not g.crash.sweep(old,f.p,DT,false).is_empty():clear=false
		if f.state=="rollout":
			contact=true
			if f.brakes and f.ground_v>0:checked_brakes=true
		if f.state in ["parked","dead"]:break
	print(field.label," touchdown ",f.touchdown," pos ",field.local(f.p)," ",f.state," ",f.reason)
	check(contact and checked_brakes and clear and f.state=="parked" and f.cable<0,"real wheels and brakes, obstacle-free approach")
	check(f.ammo.bomb==0 and f.fuel<0.3 and f.hp.guns<1,"no refill before stopping")
	g._resolve_sortie(f.p,DT,[])
	check(f.state=="service","stop authorizes service")
	for i in 59:g.simulate(DT)
	check(f.state=="service" and f.ammo.bomb==0,"full second of service")
	g.simulate(DT)
	check(f.state=="deck" and f.p.distance_to(field.pos+field.basis*Vector3(0,17.55,field.half_length-105))<0.2 and f.fuel==1 and f.ammo.bomb==2 and f.hp.guns==1,"island stores and damage restored")
	g.pilot.cycle_weapon(1)
	g.pilot.cycle_weapon(1)
	check(g.war.weapon=="bomb","runway still carries bombs")
	g.flight_key(KEY_B)
	f.power=1
	for i in 620:
		g.simulate(DT)
		if f.speed>f.rotation_speed()+2:break
	check(f.speed>=f.rotation_speed() and f.state=="deck","explicit rotation required")
	g.simulate(DT,0,0,0,0.75)
	check(f.state=="air" and f.vel.y>0 and absf(field.local(f.p).x)<0.05 and f.vel.dot(-field.basis.z)>44,"manual departure along centerline")
	f.launches=0

func hand_flown():
	line_up()
	var f=g.f
	var field=active
	f.set_manual(false)
	g.drive.reset(false)
	f.p=field.pos+field.basis*Vector3(0,24.3,field.half_length-96)
	f.speed=51.0
	f.gear=1
	f.gear_cmd=1
	f.flaps=1
	f.flap_cmd=1
	f.power=0.23
	f.pitch=-0.063
	f.target_p=f.pitch
	f.vel=f.forward()*f.speed
	f.attitude()
	var rolled:=false
	for i in 540:
		var brake:bool=f.state=="rollout"
		rolled=rolled or brake
		g.simulate(DT,0,0,0,0,false,brake)
		if f.state in ["service","dead"]:break
	check(rolled and not g.guidance and f.state=="service" and f.cable<0,"hand flown wheel landing and brakes")
	for i in 60:g.simulate(DT)
	check(f.state=="deck" and f.runway and g.landing_base()==field,"manual recovery preserves base")

func late_sortie():
	# The carrier must still be reachable after a full-length land battle.
	var f=g.f
	f.state="air"
	f.use_strip()
	for i in 1920:g.home.update(1.0,g)
	check(g.home.pos.distance_to(g.land.center)<9600,"offshore supply route")
	f.respot(g.home,true)
	g.navigate=false
	g.flight_key(KEY_N)
	g.flight_key(KEY_L)
	check(g.guidance and not f.runway,"late carrier approach")
	for i in 3200:
		active.step(DT)
		g.home.update(DT,g)
		g.assist(DT)
		f.step(DT,g.home,0,0,0,0,false,false,g.guidance)
		g.approach.after_step()
		if f.state in ["parked","dead"]:break
	check(f.state=="parked" and f.cable>=0,"late carrier trap")
	f.respot(g.home)
	f.power=1
	f.brakes=false
	for i in 660:
		g.home.update(DT,g)
		f.step(DT,g.home,0,0,0,1,false,false)
		if f.state!="deck":break
	check(f.state=="air" and f.vel.y>0 and f.p.z>g.home.pos.z-127,"late manual relaunch")

func reserve_waves():
	var field=active
	g.land.phase=g.land.zones.size()-1
	g.raids.active=true
	if g.flagship!=null:g.flagship.parts.deck=0.0
	for a in g.planes:a.gone=true
	var n:int=g.raids.reinforcements
	for base in g.fields:base.impact(base.center,"bomb")
	g.raids.step(g,30)
	check(g.raids.reinforcements==n,"airfield strike stops enemy launch")
	for base in g.fields:base.step(base.repairs+DT)
	g.raids.step(g,5)
	check(g.raids.reinforcements==n+1,"first aircraft only when both runways reopen")
	g.raids.step(g,7.1)
	check(g.raids.reinforcements==n+2 and g.fields.all(func(b):return b.traffic!=null and b.stage=="depart"),"reserve flight uses repaired runway in ninth sector")
	var sortie=field.traffic
	if sortie!=null:
		for i in 105:sortie.update(DT,g)
		var from:Vector3=sortie.pos
		field.impact(field.center,"bomb")
		for i in 180:
			sortie.update(DT,g)
			if sortie.gone:break
		check(sortie.gone and field.basis.z.dot(sortie.pos-from)<0 and sortie.vel.length()<0.1,"damaged runway aborts AI departure after braking")
		field.step(field.repairs+DT)
	var size:int=g.planes.size()
	for i in 12:
		for a in g.planes:a.gone=true
		for base in g.fields:base.step(26)
		g.raids.step(g,19)
		g.raids.step(g,7.1)
	check(g.planes.size()<=size+1 and g.raids.reinforcements>=n+24,"airframes reused across sustained waves")

func denial():
	var field=active
	var f=g.f
	line_up()
	g.flight_key(KEY_L)
	var p:Vector3=field.center
	g.land.hit([p],"bomb",0)
	var y:float=g.land.terrain.height_at(p)
	check(field.repairs>0 and not field.usable() and y<field.center.y-1,"bomb closes and deforms runway")
	g.assist(DT)
	check(g.approach.going_around and f.power>0.99,"crater forces go-around")
	g.approach.cancel()
	field.step(field.repairs+DT)
	check(field.usable() and absf(g.land.terrain.height_at(p)-field.center.y)<0.1,"runway repaired")
	var site:Vector2=field.hangars[0]
	field.impact(field.world(Vector3(site.x,4,site.y)),"rocket")
	check(not field.usable() and field.damage=="机库","hangar strike")
	field.step(field.repairs+DT)
	f.runway=true
	f.respot(field)
	f.recoveries=1
	f.state="parked"
	f.ammo.bomb=0
	var original:Vector3=f.p
	check(f.begin_service(field),"interrupted service started")
	control(g.japanese)
	check(not field.usable() and f.p==original and f.ammo.bomb==0 and f.state=="deck","capture cancels supply in place")
	var fitted:int=g.loadout
	g.change_loadout()
	check(g.loadout==fitted and f.ammo.bomb==0,"cannot bypass denial by changing stores")
	field.step(13)
	check(not field.usable() and field.operational(),"enemy holds airfield")
	line_up()
	check(g.landing_base()!=field,"cannot recover at hostile base")

func traffic(friend:bool):
	var field=active
	var f=g.f
	f.use_strip()
	f.respot(g.home)
	var a
	if friend:
		a=Wingman.new()
		a.setup(g,"ground",null,0,false,true)
		a.staged=false
		a.state="launch"
		g.allies.append(a)
	else:
		a=g.new_enemy("fighter",field.pos,0,1,true)
	check(field.depart(a,friend),"departure permission")
	check(not field.cleared(friend),"single runway")
	g.field=g.fields[1-g.fields.find(field)]
	var rolled:=false
	var returned:=false
	var wheels:=false
	var clearance:=INF
	var n:int=field.recoveries
	for i in 60*159:
		g.t+=DT
		field.step(DT)
		if friend:a.step(DT,g,g.wing)
		else:a.update(DT,g)
		if field.stage in ["base","final","depart"]:
			clearance=minf(clearance,a.pos.y-g.land.terrain.height_at(a.pos))
		if field.stage=="depart" and a.vel.length()>26 and a.pos.y<field.center.y+3:rolled=true
		if not returned and field.stage=="" and a.pos.y>field.center.y+50:
			a.returning=true
			if friend:a.state="return"
			field.step(4)
			returned=true
		if field.stage=="brake" and a.pos.y<field.center.y+2 and a.vel.length()>10:wheels=true
		if a.dead or a.gone or field.recoveries>n:break
	print("Traffic ",friend," rolled=",rolled," airborne=",returned," wheels=",wheels," recovered=",field.recoveries-n," last ",field.local(a.pos)," ",field.stage)
	check(clearance>1.40,"AI pattern terrain clearance %.2f m"%clearance)
	check(rolled and returned and wheels and field.recoveries==n+1,"AI takeoff, approach and braked landing")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		g.restart(false,false,"okinawa" if jp else "iwo")
		check(g.fields.size()==2 and g.fields[0].index==2 and g.fields[1].index==4,"two fields per island")
		for base in g.fields:
			active=base
			check(base.usable()==jp,"initial owner")
			if not jp:
				control(true)
				check(not base.operational(),"wait for consolidation")
				base.step(13)
		for base in g.fields:
			active=base
			arrive()
			hand_flown()
			traffic(true)
			denial()
			traffic(false)
		var a=g.fields[0]
		var b=g.fields[1]
		a.impact(a.center,"bomb")
		check(not a.operational() and b.operational(),"other field remains operational")
		b.impact(b.center,"bomb")
		a.step(63)
		check(a.operational() and not b.operational(),"repairs independent")
		b.step(63)
		late_sortie()
		reserve_waves()
		await process_frame
	g.restart(true)
	check(g.field==null and g.fields.is_empty() and not g.f.runway and g.landing_base()==g.home,"return to normal carrier")
	g.free()
	print("ISLAND AIRFIELD ",count-failed," / ",count)
	quit(int(failed>0))
