extends SceneTree
const Game=preload("res://game.gd")
const Armor=preload("res://armor.gd")
const DT:=1.0/60.0
var g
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

func reset():
	for shot in g.war.shots:shot.model.queue_free()
	g.war.shots.clear()

func trial(jp:bool):
	g.japanese=jp
	g.bay.open("okinawa" if jp else "iwo")
	g.bay.select(1)
	g.bay.launch()
	var v=g.armor
	var u=v.u
	var l=g.land
	for other in l.units:
		if other!=u:other.dead=true
	l._index_units()
	var field=g.fields[0]
	u.pos=field.world(Vector3(0,0,95))
	u.heading=field.heading
	u.pose(l.terrain,0)
	v._base=u.pos
	v._sync()
	v.yaw=u.heading
	v.pitch=0
	for i in 60:v.aim(DT)
	var stations:Array=v.guns.stations
	check(stations.size()==(2 if jp else 3),"per-vehicle stations")
	check(v.shoot("ap"),"main gun")
	var main_delay:float=u.reload
	check(v.shoot("mg") and not v.shoot("mg"),"trigger and independent clocks")
	check(g.war.shots.size()==(2 if jp else 4),"forward-only salvo")
	check(u.reload==main_delay,"MG cannot reload the cannon")
	var first:Dictionary=stations[0]
	var puff=g.fx._particles[-2*(1 if jp else 3)]
	var gunpoint:Vector3=first.muzzle
	first.muzzle+=Vector3.RIGHT*0.18
	g.fx.step(DT,g.ships,g.cam.position)
	check(puff.position.distance_to(first.muzzle+first.dir*0.075)<0.001,"moving flash follows muzzle")
	first.muzzle=gunpoint
	for t in 5:g.fx.step(DT,g.ships,g.cam.position)
	check(not g.fx._particles.has(puff),"short flash ends between shots")
	reset()
	for i in stations.size():
		v.cycle_station()
		var station:Dictionary=stations[i]
		var pivot:float=u.mount.rotation.y
		for t in 32:v.aim(DT)
		var old:int=station.ammo
		var key:String=station.key
		var fwd:Vector3=-u.model.basis.z
		check(station.dir.dot(fwd)*(-1 if key=="rear" else 1)>0.91,key+" direction")
		check(v.shoot("mg") and station.ammo==old-1,key+" fires")
		check(g.war.shots.size()==1,key+" exactly one")
		if g.war.shots.is_empty():continue
		var shot:Dictionary=g.war.shots[0]
		check(shot.ballistic.mount==key and shot.pos.distance_to(station.muzzle)<0.01,key+" real muzzle")
		check(shot.pos.distance_to(u.barrel())>0.15,key+" separate barrel")
		check(shot.v.normalized().dot(station.dir)>0.9999,key+" actual direction")
		check(shot.ballistic.caliber==station.caliber,key+" game caliber")
		if key!="coax":check(is_equal_approx(u.mount.rotation.y,pivot),key+" no turret movement")
		var foe=l.spawn("rifle",not u.us,station.muzzle+station.dir*40,0)
		foe.pos+=station.muzzle+station.dir*40-foe.aim_point()
		foe.model.position=foe.pos
		for t in 10:g.war.step(DT)
		check(foe.dead,key+" damages exposed infantry")
		check(not u.dead,key+" avoids own vehicle")
		var role:String=station.operator
		u.armor.crew[role]=0
		v.aim(1.0)
		check(not v.shoot("mg"),key+" missing operator")
		u.armor.crew[role]=1
		v.aim(1.0)
		reset()
	v.cycle_station()
	check(v.gun_mode==0,"return to linked weapons")
	u.armor.parts.breech=0.0
	u.reload=0
	for i in 80:v.aim(DT)
	check(not v.shoot("ap") and v.shoot("mg"),"broken cannon still has machine guns")
	u.mg_cooldown=0
	g.frames=20
	v._supply(7.1)
	for station in stations:check(station.ammo==station.capacity and station.belt==station.size,"restock all belts")
	reset()
	var follower=l.spawn("tank",u.us,field.world(Vector3(0,0,-20)),u.heading,false,u.vehicle)
	follower.target=l.spawn("rifle",not u.us,field.world(Vector3(0,0,-104)),0)
	follower.reload=6.0
	for t in 34:
		l.clock+=0.1
		l._support_guns(follower,0.1)
	check(follower.auxiliaries!=null and follower.auxiliaries.stations[0].ammo<900,"nearby AI covering fire")
	reset()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	for jp in [false,true]:
		trial(jp)
		g.restart(false,true)
		await process_frame
	var target=Armor.new("ha_go")
	var a:Dictionary=target.strike(Vector3(1.0,1,0),Vector3.LEFT,80,"sherman","mg",0.0,7.62)
	var b:Dictionary=target.strike(Vector3(1.0,1,0),Vector3.LEFT,80,"sherman","mg",0.0,12.7)
	check(not a.penetrated and b.penetrated,"heavy MG and light MG are distinct")
	g.queue_free()
	await process_frame
	print("MOUNTED FIRE ",checks-failed," / ",checks)
	quit(int(failed>0))
