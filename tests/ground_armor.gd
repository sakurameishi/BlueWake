extends SceneTree
# Fire through the normal island world, including the projectile sweep and
# real fortification pieces, rather than calling the damage calculator alone.
const Game=preload("res://game.gd")
const Types=preload("res://armor.gd").TYPES
const DT:=1.0/60
var g
var l
var field
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",msg)

func reset():
	for u in l.units:u.dead=true
	for s in g.war.shots:s.model.queue_free()
	g.war.shots.clear()
	l.driver=null
	l.last_armor={}
	l._index_units()

func tank(id:String,z:float,driven:bool):
	var us:bool=Types[id].us
	if driven:g.japanese=not us
	var yaw:float=field.heading+(0.0 if driven else PI)
	var u=l.spawn("tank",us,field.world(Vector3(0,0,z)),yaw,false,id)
	if driven:
		u.reload=0
		l.driver=u
		g.f.state="ground"
		g.f.p=u.pos+Vector3.UP
	return u

func aim(u,at:Vector3):
	var delta:Vector3=at-u.model.transform*(u.mount.transform*u.gun.position)
	var t:float=delta.length()/u.spec.velocity
	delta.y+=4.905*t*(t+DT)
	var v:Vector3=u.model.basis.transposed()*delta
	u.mount.rotation.y=atan2(-v.x,-v.z)
	u.gun.rotation.x=atan2(v.y,Vector2(v.x,v.z).length())

func shoot(u,at:Vector3,ammo:String):
	aim(u,at)
	var n:int=g.war.shots.size()
	check(l.fire_driver(ammo),"accepted "+u.vehicle+" "+ammo)
	check(not l.fire_driver(ammo),"no second shot during reload")
	check(g.war.shots.size()-n==(4 if u.vehicle=="m16" else 1),"number of live barrels")
	for i in 30:g.war.step(DT)
	check(not u.dead,"does not strike own hull")

func range_trials():
	for id in ["m16","ta_se","tk94"]:
		reset()
		var u=tank(id,100,true)
		var inf=l.spawn("rifle",not u.us,field.world(Vector3(0,0,-20)),0)
		shoot(u,inf.aim_point(),"he" if id=="ta_se" else "mg")
		check(inf.dead,id+" can engage exposed infantry")
	reset()
	var small=tank("ta_se",100,true)
	var heavy=tank("pershing",-21,false)
	shoot(small,heavy.aim_point(),"ap")
	check(not heavy.dead and not l.last_armor.is_empty() and not l.last_armor.penetrated,"autocannon stopped by heavy glacis")
	reset()
	var quad=tank("m16",100,true)
	var light=tank("ha_go",-20,false)
	shoot(quad,light.aim_point(),"mg")
	check(l.last_armor.get("penetrated",false),"heavy machine gun penetrates thin armour")
	reset()
	var main=tank("pershing",95,true)
	var medium=tank("chi_ha",-25,false)
	shoot(main,medium.aim_point(),"ap")
	var record:Dictionary=l.last_armor
	check(record.get("id")=="chi_ha" and record.get("serial",0)>0 and record.penetrated and not record.fragments.is_empty(),"replay contains actual hit and fragment path")
	check(main.reload>7 and l.fire_driver("mg"),"main gun and machine gun load independently")
	reset()
	main=tank("sherman",90,true)
	main.armor.parts.breech=0.0
	main.train(main.pos+main.model.basis.x*133,0.4)
	check(not l.fire_driver("ap") and absf(main.mount.rotation.y)>0.01,"failed breech still permits turret traverse")
	main.armor.parts.left=0.0
	main.repairing=true
	main.vel=Vector3.RIGHT
	for i in 75:l._service(main,0.1)
	check(main.armor.parts.left==0,"cannot repair in motion")
	main.vel=Vector3.ZERO
	for i in 75:l._service(main,0.1)
	main.repairing=false
	check(main.tracks==1.0 and main.armor.parts.breech==1.0,"stationary repair restores track and gun")
	main.armor.parts.turret=0.0
	var angle:float=main.mount.rotation.y
	main.train(main.pos-main.model.basis.x*200,2.0)
	check(main.mount.rotation.y==angle and l.fire_driver("ap"),"jammed turret can shoot along its locked azimuth")
	reset()
	quad=tank("m16",100,true)
	var hidden=l.spawn("rifle",false,field.world(Vector3(0,0,-20)),0)
	l.forts.place("wall",field.world(Vector3(0,0,-5)),field.heading)
	shoot(quad,hidden.aim_point(),"mg")
	check(not hidden.dead,"a real intact wall intercepts the burst")
	reset()
	quad=tank("m16",100,true)
	var aircraft=g.new_enemy("fighter",quad.pos+quad.model.basis*Vector3(0,65,-176),PI,1)
	aircraft.vel=Vector3.ZERO
	aircraft.model.position=aircraft.pos
	var full:Dictionary=aircraft.hp.duplicate()
	shoot(quad,aircraft.pos,"mg")
	check(aircraft.hp!=full,"AA vehicle strikes a low aircraft")
	aircraft.dead=false
	quad.reload=0
	l.driver=null
	var before:int=l.flak_rounds[1]
	for i in 12:
		quad.reload-=0.1
		l._mobile_aa(quad,0.1)
	check(l.flak_rounds[1]>before,"AI mobile AA tracks and engages aircraft")
	reset()
	var casualty=tank("chi_ha",85,true)
	casualty.armor.fire=0.04
	l._service(casualty,0.1)
	casualty.burn_time=0
	l._cleanup()
	check(casualty.dead and casualty in l.units and not casualty.model.is_queued_for_deletion(),"retain destroyed driver during debrief")

func advance_front():
	# One tank in the formation is player controlled. Neither the route planner
	# nor an AI target scan may steer or fire the player's vehicle.
	var start:Vector3=l.front.beaches[1].edge+l.front.beaches[1].inland*37.0
	var u=l.spawn("tank",true,start,0,false,"pershing")
	u.post=1
	l.driver=u
	g.f.state="ground"
	g.f.p=u.pos+Vector3.UP
	var first:=Vector2(u.pos.x,u.pos.z)
	var fired:=0
	for frame in 960:
		g.frames+=1
		for s in g.war.shots:
			if s.get("ballistic",{}).has("vehicle"):fired+=1
		g.war.step(DT)
		l.step(DT)
		g.fx.step(DT,g.ships,g.cam.position)
	check(l.clock>15 and l.front.wave>0,"front continues while player is on land")
	check(l.ground_rounds[1]>0 and l.ground_rounds[2]>0,"both forces exchange fire")
	check(fired>0,"AI uses physical vehicle rounds near player")
	check(Vector2(u.pos.x,u.pos.z)==first and u.target==null and l.ground_rounds[0]==0,"route AI leaves player control alone")
	print(l.code," ground exchange ",l.ground_rounds," driver alive ",not u.dead)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for code in ["iwo","okinawa"]:
		g.japanese=false
		g.low_spec=true
		g.restart(false,false,code)
		l=g.land
		field=g.fields[0]
		var fleet:={}
		for u in l.units:
			if u.kind=="tank":fleet[u.vehicle]=true
		for roster in preload("res://armor.gd").ROSTERS:
			for id in roster:check(fleet.has(id),code+" deploys "+id)
		for roster in preload("res://armor.gd").EAST_ROSTERS:
			for id in roster:check(not fleet.has(id),code+" excludes "+id)
		range_trials()
		g.restart(false,false,code)
		l=g.land
		advance_front()
		await process_frame
	g.queue_free()
	await process_frame
	print("GROUND ARMOR ",checks-failed," / ",checks)
	quit(int(failed>0))
