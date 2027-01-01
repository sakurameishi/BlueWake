extends SceneTree
# Use each campaign's real runway as a flat, repeatable lane. Only the
# reinforcement and objective timers are parked for these short drills.
const Game=preload("res://game.gd")
const Contact=preload("res://ground_contact.gd")
const DT:=1.0/60.0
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

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",l.code," ",label)

func clear_lane():
	for u in l.units:u.dead=true
	for shot in g.war.shots:shot.model.queue_free()
	g.war.shots.clear()
	l._incoming.clear()
	l._index_units()

func point(x:float,z:float)->Vector3:
	return field.world(Vector3(x,0,z))

func column(us:bool,x:float,z:float):
	var u=l.spawn("rifle",us,point(x,z),field.heading+(0.0 if us else PI))
	var sign_z:=-1 if us else 1
	l.front.assign(u,field.index,PackedVector3Array([u.pos,point(x,sign_z*270),point(x,sign_z*320)]))
	l.front.march[u.serial].offset=0.0
	return u

func observation():
	clear_lane()
	var scout=column(true,0,225)
	var c=scout.encounter
	var origin:Vector3=scout.pos
	for t in 10:l._drive(scout,0.1)
	check(not c.alert(l.clock) and c.phase=="march" and field.local(origin).z-field.local(scout.pos).z>3,"unopposed march")
	var close=l.spawn("rifle",false,point(0,154),field.heading+PI)
	l.forts.place("wall",point(0,184),-field.heading)
	check(not l.forts.trace(scout.aim_point(),close.aim_point()).is_empty(),"wall obstructs near rifleman")
	l._scan(scout)
	check(scout.target==null and not c.alert(l.clock),"hidden contact does not alert")
	var far=l.spawn("rifle",false,point(31,115),field.heading+PI)
	l.clock+=0.9
	l._scan(scout)
	check(scout.target==far and c.alert(l.clock) and not c.vehicle,"visible target behind a closer screened threat")
	var seen:float=l.clock
	var last:Vector3=far.aim_point()
	check(c.seen==seen and c.point.is_equal_approx(last),"remember the visible position")
	scout.reload=0
	l._drive(scout,0.1)
	far.pos=point(1,109)
	far.pose(l.terrain,0)
	l._index_units()
	l.clock=seen+0.9
	l._scan(scout)
	check(scout.target==null and c.alert(l.clock) and c.point.is_equal_approx(last) and c.seen==seen,"lost contact freezes last observation")
	l.clock=seen+6.9
	l._scan(scout)
	check(c.alert(l.clock) and c.seen==seen,"memory persists for a short search")
	l.clock=seen+7.1
	l._scan(scout)
	origin=scout.pos
	for t in 10:l._drive(scout,0.1)
	check(not c.alert(l.clock) and c.phase=="march" and field.local(origin).z-field.local(scout.pos).z>3,"memory expires and the original march resumes")

func armor():
	clear_lane()
	var scout=column(true,0,-70)
	var tank=l.spawn("tank",false,point(0,-163),field.heading+PI)
	var before:int=l.ground_rounds[1]
	scout.reload=0
	l._scan(scout)
	var c=scout.encounter
	check(c.vehicle and c.alert(l.clock) and c.seen==l.clock and c.point.is_equal_approx(tank.aim_point()),"rifleman sees armor")
	check(scout.target==null and not l._fire(scout,0.1) and l.ground_rounds[1]==before and g.war.shots.is_empty(),"rifleman saves ammunition")
	l._drive(scout,0.1)
	check(c.phase=="evade","react to approaching armor")
	var seen:float=c.seen
	l.forts.place("wall",point(0,-106),-field.heading)
	l.clock+=0.9
	l._scan(scout)
	check(c.seen==seen,"hidden armor cannot refresh an observation")

func displacement():
	clear_lane()
	var scout=column(true,0,-215)
	var enemy=column(false,0,-307)
	var wall:=point(9,-220)
	l.forts.place("wall",wall,-field.heading)
	l._scan(scout)
	var c=scout.encounter
	check(scout.target==enemy,"wall to the side leaves an open line")
	c.incoming(l.clock,1.35)
	l._drive(scout,0.1)
	check(c.phase=="evade" and c.refuge and field.local(c.goal).x>4,"prefer actual cover on the flank")
	for i in 28:
		l.clock+=0.1
		l._drive(scout,0.1)
		scout.pose(l.terrain,0.1)
	l._scan(scout)
	check(scout.target==null and not l.forts.trace(scout.aim_point(),enemy.aim_point()).is_empty(),"break sight behind an intact wall")
	l.forts.blast(wall+Vector3.UP,15,6)
	l._scan(scout)
	check(scout.target==enemy,"a breach restores sight without waiting for the order to change")

	clear_lane()
	var shooter=column(true,0,88)
	var ally=column(true,0,64)
	var target=column(false,0,-60)
	shooter.reload=0.0
	l._scan(shooter)
	l._drive(shooter,0.1)
	var before:int=l.ground_rounds[1]
	l._fire(shooter,0.1)
	check(shooter.target==target and l.ground_rounds[1]==before,"no shot through ally")
	l.clock+=0.1
	l._drive(shooter,0.1)
	check(shooter.encounter.phase=="clear","look for a new lane after a friendly obstruction")
	for i in 31:
		l.clock+=0.1
		shooter.reload-=0.1
		l._drive(shooter,0.1)
		shooter.pose(l.terrain,0.1)
		l._fire(shooter,0.1)
	check(absf(field.local(shooter.pos).x)>3.0 and l.ground_rounds[1]>before and not ally.dead,"move around the screen before firing")

	clear_lane()
	var tank=l.spawn("tank",true,point(0,70),field.heading)
	l.front.assign(tank,field.index,PackedVector3Array([tank.pos,point(0,-200),point(0,-270)]))
	var hostile=l.spawn("tank",false,point(0,-65),field.heading+PI)
	l._scan(tank)
	tank.encounter.incoming(l.clock,1.4)
	tank.reload=0
	var start:Vector3=tank.pos
	before=l.ground_rounds[1]
	for i in 10:
		l.clock+=0.1
		l._drive(tank,0.1)
		tank.pose(l.terrain,0.1)
		l._fire(tank,0.1)
	check(tank.pos.distance_to(hostile.pos)>start.distance_to(hostile.pos)+1.0 and cos(tank.heading-field.heading)>0.4,"reverse under fire without exposing the rear")
	check(tank.target==hostile and l.ground_rounds[1]==before,"hold heavy cannon while retreating")

func engagement():
	clear_lane()
	l.rng.seed=41007
	var squad:={}
	for team in 2:
		for n in 12:
			var u=column(team==0,(n%6)*3-7.5+team,(84+int(n/6)*9)*(1 if team==0 else -1))
			squad[u.serial]=u
	var fired:={}
	var repeated:={}
	var stops:=[0,0]
	var moving_shots:=0
	for i in 12*60:
		g.frames+=1
		g.war.step(DT)
		var start:int=g.war.shots.size()
		l.step(DT)
		g.fx.step(DT,g.ships,g.cam.position)
		for j in range(start,g.war.shots.size()):
			var id:int=g.war.shots[j].get("ballistic",{}).get("serial",-1)
			if not squad.has(id):continue
			var u=squad[id]
			if u.vel.length_squared()>0.01:
				moving_shots+=1
				continue
			if u.target==null or not u.encounter.alert(l.clock):continue
			stops[int(u.us)]+=1
			if fired.has(id):repeated[id]=true
			fired[id]=true
	print(l.code," stationary shots ",stops," repeat shooters ",repeated.size()," moving shots ",moving_shots)
	check(stops[0]>0 and stops[1]>0,"both columns halt and shoot")
	check(not repeated.is_empty(),"resume shooting after reloading")
	check(moving_shots==0,"no aimed shots while running")

# Inspect live landing forces before replacing them with matched columns.
# Both a close observer and the carrier's distant simulation must process
# contacts even when nobody issues an order.
func landings(near:bool):
	if near:
		g.f.p=l.zones[1]+Vector3.UP*90
		g.cam.position=g.f.p
	var paired_ticks:=0
	var active_ticks:=0
	for i in 7*60:
		g.frames+=1
		g.war.step(DT)
		l.step(DT)
		g.fx.step(DT,g.ships,g.cam.position)
		if i%18!=17:continue
		var walking:=[]
		var covering:=[]
		for u in l.units:
			if u.dead or u.kind!="rifle" or u.encounter.slot<0:continue
			if u.encounter.phase=="cover" and u.vel.length_squared()<0.01 and u.target!=null and not u.target.dead:
				covering.append(u)
			elif u.encounter.phase in ["bound","flank"] and u.vel.length_squared()>0.01:
				walking.append(u)
		if not walking.is_empty():active_ticks+=1
		for u in covering:
			if walking.any(func(v):return v.us==u.us and v.post==u.post and v.encounter.slot!=u.encounter.slot and v.pos.distance_squared_to(u.pos)<68*68):
				paired_ticks+=1
				break
	print(l.code," near ",near," mobile group samples ",active_ticks," paired ",paired_ticks," rounds ",l.ground_rounds)
	check(paired_ticks>=2,"natural landing groups cover a moving element")
	check(l.ground_rounds[1]>0 and l.ground_rounds[2]>0,"both landing forces fire unprompted")

# Stationary targets let one complete exchange of roles play out without
# casualties changing the membership. Live projectile impacts are exercised
# separately by engagement().
func maneuver():
	clear_lane()
	var group:=[]
	var entry:={}
	for i in 10:
		var u=column(true,3*i-13.5,98)
		group.append(u)
		entry[u.serial]=field.local(u.pos)
	var tank=l.spawn("tank",true,point(19,106),field.heading)
	l.front.assign(tank,field.index,PackedVector3Array([tank.pos,point(19,-270),point(19,-320)]))
	l.front.march[tank.serial].offset=0.0
	group.append(tank)
	column(false,0,-100)
	var shots:=[0,0]
	var pushes:=[0,0]
	var moved:={}
	var covered:={}
	var lateral:=0.0
	var supporting:=0
	var follow:=0
	var simultaneous:=0
	var unscheduled:=0
	for step in 130:
		l.clock+=0.1
		if step%10==0:
			l._index_units()
			for u in group:l._scan(u)
			Contact.coordinate(l.clock,l.units,false,l.driver)
		var moving:=0
		var firing:=0
		for u in group:
			u.reload-=0.1
			l._drive(u,0.1)
			u.pose(l.terrain,0.1)
			var before:int=l.ground_rounds[1]
			l._fire(u,0.1)
			var fired:bool=l.ground_rounds[1]>before
			var c=u.encounter
			var velocity:Vector3=field.basis.transposed()*u.vel
			if u==tank:
				if c.phase=="support" and fired and u.vel.length_squared()<0.01:supporting+=1
				if c.phase=="follow" and velocity.z< -0.5:follow+=1
				continue
			if c.slot<0:continue
			if c.phase=="cover" and fired and u.vel.length_squared()<0.01:
				shots[c.slot]+=1
				firing+=1
				covered[u.serial]=true
			if c.phase in ["bound","flank"] and velocity.z< -0.5:
				if c.slot!=floori(l.clock/4)%2:unscheduled+=1
				pushes[c.slot]+=1
				moving+=1
				moved[u.serial]=true
			if c.phase=="flank":
				lateral=maxf(lateral,absf(field.local(u.pos).x-entry[u.serial].x))
		if firing>0 and moving>0:simultaneous+=1
	var switched:=0
	for id in moved:
		if covered.has(id):switched+=1
	print(l.code," cover shots ",shots," advancing ticks ",pushes," switched ",switched," simultaneous ",simultaneous," lateral ",lateral," support ",supporting," following ",follow)
	check(shots.min()>0 and pushes.min()>0,"both groups cover and advance")
	check(unscheduled==0,"four-second bounds alternate by slot")
	check(switched>=2 and simultaneous>0,"same soldiers exchange roles and cover teammates in motion")
	check(lateral>4,"flanking group physically leaves its lane")
	check(supporting>0 and follow>0,"tank stops to fire and catches up")

# A radio report may not bypass the follower's own sight.
func reports():
	clear_lane()
	l.forts.place("wall",point(0,284),-field.heading)
	var follower=column(true,0,325)
	var scout=column(true,25,325)
	var remote=column(true,0,420)
	var different=column(true,0,322)
	different.post=(field.index+1)%l.zones.size()
	var driver=l.spawn("tank",true,point(0,318),field.heading)
	driver.post=field.index
	var enemy=column(false,0,215)
	l._scan(follower)
	l._scan(scout)
	check(scout.target==enemy and follower.target==null,"one scout sees past the wall")
	var c=follower.encounter
	var reported:Vector3=enemy.aim_point()
	var seen:float=l.clock
	Contact.coordinate(l.clock,l.units,false,driver)
	check(c.alert(l.clock) and c.seen==seen and c.direct<seen and c.point.is_equal_approx(reported),"report the last sighting to the nearby squad")
	check(not remote.encounter.alert(l.clock) and not different.encounter.alert(l.clock),"no cross-post or distant reports")
	check(not driver.encounter.alert(l.clock) and not enemy.encounter.alert(l.clock),"no reports to the driver or opposing team")
	follower.reload=0
	check(follower.target==null and not l._fire(follower,0.1) and g.war.shots.is_empty(),"a report cannot authorize blind fire")
	scout.dead=true
	enemy.pos=point(1,210)
	enemy.pose(l.terrain,0)
	l._index_units()
	for t in 8:
		l.clock+=1.0
		l._scan(follower)
		Contact.coordinate(l.clock,l.units,false,driver)
	check(c.seen==seen and c.point.is_equal_approx(reported) and not c.alert(l.clock),"no secondhand refresh after losing the scout")

# Put a defensive perimeter on the same unobstructed strip. The garrison
# should redeploy within the post, even with an enemy visible for 20 s.
func garrison():
	clear_lane()
	var center:Vector3=l.zones[field.index]
	l.zones[field.index]=point(0,80)
	var defenders:=[]
	for i in 6:
		var u=l.spawn("rifle",false,point(i*4-10,80),field.heading)
		u.post=field.index
		defenders.append(u)
	column(true,0,-100)
	var max_radius:=0.0
	var cover:=0
	for step in 200:
		l.clock+=0.1
		if step%10==0:
			l._index_units()
			for u in defenders:l._scan(u)
			Contact.coordinate(l.clock,l.units,false)
		for u in defenders:
			l._drive(u,0.1)
			u.pose(l.terrain,0.1)
			if u.encounter.phase=="cover" and u.target!=null:cover+=1
			max_radius=maxf(max_radius,u.pos.distance_to(l.zones[field.index]))
	l.zones[field.index]=center
	check(cover>0 and max_radius<l.RADIUS,"defenders hold the capture zone instead of pursuing")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.japanese=false
	g.low_spec=true
	for code in ["iwo","okinawa"]:
		g.restart(false,false,code)
		l=g.land
		field=g.fields[0]
		landings(code=="iwo")
		l.transports.clear()
		l._next_cleanup=9999.0
		l._next_check=9999.0
		l.front.next=9999.0
		l.wave_ready=true
		g.f.p=field.center+Vector3.UP*30
		g.cam.position=g.f.p
		engagement()
		maneuver()
		garrison()
		observation()
		reports()
		armor()
		displacement()
		await process_frame
	g.queue_free()
	await process_frame
	print("GROUND CONTACT ",checks-failed," / ",checks)
	quit(int(failed>0))
