extends SceneTree
# End-to-end terrain, battle damage, collision and tactical-map checks.
const Game=preload("res://game.gd")
const D:=1.0/60
var checks:=0
var failed:=0
var g
func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",msg)

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func key(code:int):
	var press:=InputEventKey.new()
	press.keycode=code
	press.pressed=true
	g.sim_only=false
	g._input(press)
	g.sim_only=true

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func composition(l,low:bool):
	var rifles:=0
	var tanks:=0
	var armed:=0
	var guns:=0
	var sided:=[0,0]
	var ashore:=[0,0,0]
	var screens:=[0,0,0]
	var serials:={}
	for u in l.units:
		if u.kind=="rifle":
			rifles+=1
			sided[int(u.us)]+=1
			serials[u.serial]=true
			for i in l.front.beaches.size():
				var beach:Dictionary=l.front.beaches[i]
				if u.post!=beach.i or u.pos.distance_squared_to(beach.edge)>260*260:continue
				if u.us:ashore[i]+=1
				else:screens[i]+=1
				break
			armed+=int(u.mg_ready())
		if u.kind=="tank":tanks+=1
		if u.kind=="aa":guns+=1
		if u.kind!="landing":
			check(u.pos.y>0,"troops on land")
			for field in g.fields:
				var p:Vector3=field.local(u.pos)
				check(absf(p.x)>field.half_width+16 or absf(p.z)>field.half_length,"troops start clear of both runways")
		if u.us:check(u.post in l.front.axes[1],"no US units behind inland strongpoints")
	check(rifles==(288 if low else 504) and armed>0 and armed<rifles,"selective MG issue and infantry scale")
	check(sided[0]==sided[1] and serials.size()==rifles,"independent, balanced ground forces")
	check(ashore.min()>=(42 if low else 75) and screens.min()>=(18 if low else 27),"each landing sector has an assault force and a forward screen")
	check(tanks==(18 if low else 30) and guns==(12 if low else 22),"armoured and AA scale")
	check(l.zones.size()==9 and l.objectives.size()==9,"nine posts and their cover")
	var posts:=preload("res://theatre.gd").posts(l.code)
	for i in 9:
		check(l.strength_jp[i]>0 and not l.owners[i],"all posts initially garrisoned")
		if not l.front.axes[1].has(i):check(l.strength_us[i]==0,"uncaptured inland post has no US strength")
		check(l.point(posts[i].x,posts[i].y).distance_to(l.zones[i])<0.05,"zone aligned with terrain")
	check(l.zones[0].distance_to(l.zones[8])>5000,"expanded front")
	check(l.front.axes[1].size()==(2 if l.code=="iwo" else 3),"landing axes")
	l.owners[1]=true
	l.front.rebuild()
	check(1 in l.front.axes[1][0] and not l.front.axes[1].has(8),"only linked roads open")
	l.owners[1]=false
	l.front.rebuild()
	check(not l.front.axes[1].has(0),"counterattack closes roads")
	print(l.code," low=",low," men=",rifles," tanks=",tanks," guns=",guns)

func empty(l):
	for u in l.units:u.dead=true
	l._index_units()

func reinforcement_checks(l):
	# Vacate both infantry formations at a real beach. Reserves must come
	# from the coast and the connected inland road, never the capture point.
	var first:int=l._next_serial
	for u in l.units:
		if u.kind=="rifle" and u.post==1:u.dead=true
	l._index_units()
	l.front.regroup()
	check(not l.front.pending.is_empty() and l._next_serial==first,"wave reserved before creating the new units")
	var peak:=0
	for i in 240:
		if l.front.pending.is_empty():break
		var prev:int=l._next_serial
		l.front.arrive(1.0/60)
		peak=maxi(peak,l._next_serial-prev)
	var arrivals:=[0,0]
	for u in l.units:
		if u.serial<first or u.post!=1 or u.kind!="rifle":continue
		arrivals[int(u.us)]+=1
		if u.us:
			check(l.front.beaches.any(func(b):return b.i==1 and b.edge.distance_squared_to(u.pos)<140*140),"landed replacement")
		else:
			check(l.front.march.has(u.serial) and l.front.march[u.serial].from>=0,"inland reserve on a road")
	check(arrivals.min()==(12 if l.expanded else 8) and peak==1 and l.front.pending.is_empty(),"both sides replenish across separate frames")

func control_checks(code:String):
	var l=g.land
	composition(l,false)
	var before:int=l.units.size()
	for i in 500:l._landings(0.1)
	check(l.units.size()==before+24,"three transports unload whole squads")
	for boat in l.transports:
		check(boat.cargo.is_empty() and boat.model.get_node("Ramp").rotation.x< -1.3,"shore ramp and disembark")
	l._wave()
	check(l.column.size()==3 and l.column[1].mg_ready(),"mixed tank reinforcements")
	var b=l._batteries[0]
	var old_pos:Vector3=b.mount.pos
	b.mount.hurt(2,old_pos,l.models)
	l._cleanup()
	check(b.mount==null and b.due>l.clock+80,"destroyed AA stays out of action")
	l.clock=b.due+0.1
	l._cleanup()
	check(b.mount!=null and not b.mount.dead and b.mount.pos.distance_to(old_pos)>10,"replacement battery in alternate position")
	reinforcement_checks(l)
	empty(l)
	l._progress(1.0)
	check(l.strength_us.count(0)==9 and l.strength_jp.count(0)==9 and l.control.count(0.0)==9,"no capture from afar")
	var v=l.spawn("tank",false,l.zones[0]+Vector3.RIGHT*44,PI)
	var u=l.spawn("tank",true,l.zones[0]-Vector3.RIGHT*44,0)
	l._progress(1.0)
	check(l.strength_us[0]==3 and l.strength_jp[0]==3 and l.control[0]==0,"equal forces contest")
	v.turret=0
	l._progress(10.0)
	check(l.strength_jp[0]==0 and l.control[0]>0,"disabled enemy tank cannot halt unassisted advance")
	var base:float=l.control[0]
	check(l.command("infantry",l.zones[0]),"request local reinforcements")
	check(l.command("armor",l.zones[2]),"second front simultaneously directed")
	check(l.rally_until[0]<0 and l.orders[0].has("rifle") and l.orders[2].has("tank"),"click does not count as arrival")
	l.clock+=8.0
	l._progress(1.0)
	check(l.rally_until[0]<0,"missing unit cannot claim an order")
	l.spawn("rifle",true,l.zones[0]+Vector3.LEFT*48,0).post=0
	l._progress(1.0)
	check(l.rally_until[0]>l.clock and l.rally_until[2]<0,"actual arrival only on affected front")
	var target=l.spawn("rifle",false,l.zones[0]+Vector3.RIGHT*68,PI)
	l.hit([target.aim_point(),target],"gun",1,true)
	l.designated_hit([l.zones[0]+Vector3.UP*45],"gun",1,false)
	check(l.support_until[0]<0,"automatic strike and misses do not claim support")
	target=l.spawn("rifle",false,l.zones[0]+Vector3.RIGHT*68,PI)
	l.hit([target.aim_point(),target],"gun",0)
	check(l.support_until[0]>l.clock and l.support_until[1]<0,"pilot suppresses local reinforcements")
	var old:float=l.control[0]
	l._progress(10.0)
	check(l.control[0]-old>base,"physical air strikes hasten the advance")
	var gun=l.spawn("tank",false,l.zones[1]+Vector3.RIGHT*64,PI)
	l.designated_hit([gun.aim_point(),gun],"shell",1,false)
	check(l.support_until[1]>l.clock,"directed cruiser strike")
	var early:float=l.support_until[1]-l.clock
	l.clock=1125
	target=l.spawn("rifle",false,l.zones[1]+Vector3.RIGHT*68,PI)
	l.hit([target.aim_point(),target],"gun",0)
	check(l.support_until[1]-l.clock>early*2 and not l.owners[1],"late reinforcements stay longer but must take the ground")
	u.pos=l.zones[0]+Vector3.LEFT*(l.RADIUS+3)
	l._progress(1)
	check(l.strength_us[0]==1,"out of circle armor does not count")
	empty(l)
	for i in 9:
		l.spawn("tank",true,l.zones[i]+Vector3.LEFT*42,0).post=i
	l._progress(l.CAPTURE*2)
	check(l.owners.count(true)==9 and not g.ops.done and l.flips==9,"all nine fall, consolidation still needed")
	l._progress(l.SECURE-1)
	check(not g.ops.done,"no premature victory")
	empty(l)
	l.spawn("tank",false,l.zones[6]+Vector3.LEFT*42,PI).post=6
	l._progress(l.CAPTURE*2)
	check(l.flips==10 and not l.owners[6] and l.hold_time==0,"counterattack restores control and resets timer")
	empty(l)
	l.spawn("tank",true,l.zones[6]+Vector3.LEFT*42,0).post=6
	l._progress(l.CAPTURE*2)
	l._progress(l.SECURE)
	check(g.ops.done and l.flips==11 and l.phase==9 and l.results.count("taken")==9,"recapture completes attack")
	for jp in [false,true]:
		g.japanese=jp
		g.low_spec=true
		g.restart(false,false,code)
		l=g.land
		composition(l,true)
		reinforcement_checks(l)
		empty(l)
		for i in 8:
			l.spawn("tank",true,l.zones[i]+Vector3.LEFT*42,0).post=i
		l._progress(l.CAPTURE*2)
		l.clock=l.LIMIT-1
		l._progress(1.0)
		check(l.owners.count(true)==8 and not g.ops.done and not g.f.mission_failed,"eighth loss cannot end battle")
		l.clock=l.LIMIT
		l._progress(1)
		check(g.ops.done==jp and g.f.mission_failed!=jp,"one sector surviving time limit")
	g.restart(false,false,code)
	l=g.land
	empty(l)
	for i in 9:l.spawn("tank",true,l.zones[i]+Vector3.LEFT*42,0).post=i
	l._progress(l.CAPTURE*2)
	l._progress(l.SECURE)
	check(g.f.mission_failed and not g.ops.done and l.results.count("lost")==9,"full sustained loss defeats defenders")
	g.low_spec=false
	g.japanese=false

func armor_checks():
	# A clear runway keeps line of sight identical for all target choices.
	var l=g.land
	for u in l.units: u.dead=true
	var gun=l.spawn("tank",true,g.fields[0].world(Vector3(0,0,90)),g.fields[0].heading)
	var soldier=l.spawn("rifle",false,g.fields[0].world(Vector3(25,0,54)),PI)
	var enemy=l.spawn("tank",false,g.fields[0].world(Vector3(0,0,-85)),PI)
	var screen=l.spawn("tank",true,g.fields[0].world(Vector3(0,0,12)),0)
	l._scan(gun)
	check(gun.target==enemy and not soldier.dead,"friendly armour prioritises a dangerous tank")
	gun.reload=0
	var sent:int=l.ground_rounds[1]
	l._fire(gun,1.0)
	check(l.ground_rounds[1]==sent and gun.reload<0.4,"hold when ally blocks shot and retry shortly")
	screen.dead=true
	gun.reload-=0.4
	l._fire(gun,1.0)
	check(l.ground_rounds[1]==sent+1 and gun.reload>3.0,"fire on first clear retry")
	enemy.dead=true
	l._scan(gun)
	check(gun.target==soldier,"retarget after threat destroyed")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=false
	for code in ["iwo","okinawa"]:
		g.restart(false,true)
		var slot:=9 if code=="iwo" else 10
		check(g.ui.button_rect(slot)==Rect2(),"campaign hidden on home")
		g.hangar.activate(20)
		g.hangar.activate(24)
		await draw()
		var area:Rect2=g.ui.button_rect(slot)
		check(g.hangar.slots()==[9,10,27] and area.has_area() and g.ui.button_at(area.get_center())==slot,"campaign hit area")
		g.hangar.back()
		g.hangar.back()
		check(g.hangar.slots().has(20) and g.ui.button_rect(slot)==Rect2(),"return home before campaign shortcut")
		key(KEY_6 if code=="iwo" else KEY_7)
		check(g.mode=="bay" and g.land==null,"pick a vehicle before deployment")
		key(KEY_UP)
		key(KEY_ENTER)
		var l=g.land
		check(l!=null and code==g.ops.id and g.f.ammo.torpedo==0,"campaign launch and stores")
		check(l.transports.size()==3 and l.transports[0].cargo.size()==(6 if g.low_spec else 8),"embarked infantry")
		check(l.forts.sites.size()>120 and l.units.size()>24,"fortified battlefield")
		await draw()
		key(KEY_O)
		await draw()
		g.chart.click(g.chart.map_point(l.zones[1]))
		check(l.locked.distance_to(l.zones[1])<2 and l.pending,"map picking")
		var at:Vector3=g.cam.position
		key(KEY_V)
		await draw()
		check(g.chart.inspect_site and g.cam.position.distance_to(l.locked)<100 and g.t==0,"paused ground camera")
		key(KEY_V)
		check(not g.chart.inspect_site and at.distance_to(g.cam.position)<0.02,"restore flight camera")
		key(KEY_R)
		g.chart.click(g.chart.map_point(l.zones[1]))
		key(KEY_1)
		key(KEY_2)
		key(KEY_3)
		check(l.destinations.has("tank") and l.destinations.has("rifle") and l.fire_cd>0,"orders")
		check(not l.command("fire",l.zones[0]),"salvo cooldown")
		key(KEY_O)
		check(g.mode=="flying" and g.t==0,"orders do not advance time")
		for i in 830:
			l._salvos(D)
			g.war.step(D)
			l.forts.step(D)
			g.fx.step(D,g.ships,g.cam.position)
		check(l.broken>0 and l.objectives[1].dead and l.scars>0,"three naval shells hit beach positions")
		var terrain=l.terrain
		var rng:=RandomNumberGenerator.new()
		rng.seed=1234
		var valid:=true
		for i in 120:
			var p:Vector3=Vector3(rng.randf_range(-220,220),0,rng.randf_range(-719,644))+l.center
			p.y=terrain.height_at(p)
			var contact:Array=terrain.trace(p+Vector3.UP*225,p-Vector3.UP*22)
			if contact.is_empty() or p.distance_to(contact[0])>0.015: valid=false
		check(valid,"height and swept collision")
		var pt:Vector3=g.fields[1].world(Vector3(0,0,-93))
		pt.y=terrain.height_at(pt)
		var n:int=l.scars
		g.war.spawn("bomb",pt+Vector3.UP*120,Vector3.DOWN*107,0,6)
		for i in 90:
			g.war.step(D)
			l.forts.step(D)
		var y:float=terrain.height_at(pt)
		var crater:Array=terrain.trace(pt+Vector3.UP*8,pt-Vector3.UP*12)
		check(l.scars==n+1 and y<pt.y-3.6 and absf(crater[0].y-y)<0.02,"live bomb crater updates real collision")
		check(g.fields[1].repairs>0 and g.fields[0].repairs==0 and l.support_until[4]>l.clock and l.hits>0,"closing an enemy airstrip supports the airfield assault")
		check(terrain.trace(pt-Vector3.UP*2-Vector3.RIGHT,pt-Vector3.UP*2+Vector3.RIGHT).is_empty(),"shot inside crater")
		var beach:Dictionary=l.front.beaches[0]
		var water:Vector3=beach.edge-Vector3.UP*0.57
		var coast:Array=terrain.trace(water-beach.inland*220,water+beach.inland*180)
		check(not coast.is_empty(),"submerged torpedo hits shore")
		var aa
		for u in l.units:
			if u.kind=="aa" and not u.friendly:
				aa=u
				break
		var p:Vector3=aa.aim_point()
		var hit:Array=l.trace(p+Vector3.UP*35,p-Vector3.UP*2)
		check(hit.size()==2 and hit[1]==aa,"AA gun hit volume")
		l.hit(hit,"rocket",0)
		check(aa.dead and aa.model.has_meta("scorched") and l.hits>0,"AA destroyed, no longer firing")
		var ridge:=Vector3.ZERO
		for x in range(-2700,1500,280):
			for z in range(-2600,3000,340):
				var test:Vector3=l.point(x,z)
				if test.y>ridge.y:ridge=test
		var swept:Array=g.crash.sweep(ridge+Vector3.UP*51,ridge-Vector3.UP*0.1,D,false)
		check(ridge.y>64 and not swept.is_empty() and swept[1]=="ground","airframe collides above naval ceiling")
		if not swept.is_empty():
			g.f.die("撞击陆地")
			g.crash.begin(ridge+Vector3.UP*51,D,swept)
			check(g.crash.grounded and g.crash.report.contains("陆地") and g.crash.impact_time==0.0,"land impact sequence")
		g.restart(false,false,code)
		check(absf(g.land.terrain.height_at(pt)-pt.y)<0.04 and g.land.broken==0,"clean restart")
		control_checks(code)
		if code=="iwo":
			g.restart(false,false,code)
			armor_checks()
	for code in g.Ops.IDS:
		g.restart(false,false,code)
		check(g.land==null and g.ops.id==code and g.f.ammo.torpedo==1,"isolation "+code)
	g.restart(true)
	check(g.land==null and g.practice,"training isolation")
	g.queue_free()
	await process_frame
	print("LAND ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)
