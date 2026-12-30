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

func clear_front(l):
	for u in l.units:
		if u.post<=l.phase:u.dead=true

func breach(l):
	var old:int=l.phase
	clear_front(l)
	l.spawn("rifle",true,l.zones[old],0.0).post=old
	l._progress(l.BREAKTHROUGH*0.5)
	check(l.attackers==1 and "50%" in l.status_line(),"unopposed infantry telegraph breakthrough")
	l._progress(l.BREAKTHROUGH*0.5)
	check(l.phase==old+1 and l.results[old]=="lost","breakthrough costs exactly one sector")

func rally(l,kind:String):
	var tank:=kind=="armor"
	var u=l.spawn("tank" if tank else "rifle",not g.japanese,l.zones[l.phase],0)
	u.post=l.phase
	check(l.command(kind,l.zones[l.phase]),"valid command")
	l.clock+=6.2
	l._progress(0.1)
	return u

func finish_waves(l):
	for _wave_index in 3:
		if l.push>=4:break
		var before:int=l.units.size()
		l._progress(maxf(0.1,l.THRUSTS[l.code][l.push]+0.1-l.assault_clock))
		check(l.units.size()>before,"enemy advances outside the circle")

func defend(l):
	clear_front(l)
	rally(l,"infantry")
	finish_waves(l)
	l._progress(l.HOLD)
	check(not l.reinforced and not g.ops.done,"a single order cannot hold the front")
	rally(l,"armor")
	l._progress(0.2)

func control_checks(code:String):
	var l=g.land
	l._wave()
	l._progress(5.0)
	check(l.attackers==0 and l.capture_time==0.0,"no unopposed capture at range")
	clear_front(l)
	var counter=l.spawn("tank",false,l.zones[0],PI)
	var armor=l.spawn("tank",true,l.zones[0],0)
	armor.post=0
	l._progress(1.0)
	check(l.attackers==3 and l.defenders==3 and l.capture_time==0,"equal strength contests sector")
	counter.dead=true
	l._progress(l.CAPTURE*0.5)
	check(not l.committed and l.capture_time==0,"numerical advantage alone cannot launch assault")
	check(l.command("armor",l.zones[1]) and not l.committed,"wrong-sector order cannot authorize assault")
	check(l.command("infantry",l.zones[0]) and not l.committed,"orders alone do not count as arrival")
	l.clock+=7.0
	l._progress(0.1)
	check(not l.committed,"missing squad cannot report arrival")
	var soldier=rally(l,"infantry")
	check(l.committed,"soldier reaches the actual objective")
	l._progress(l.CAPTURE*0.5)
	check("50%" in l.objective() and "攻占" in l.objective(),"visible capture percentage")
	armor.pos=l.zones[0]+Vector3.RIGHT*(l.RADIUS+2)
	soldier.dead=true
	l._progress(1.0)
	check(l.capture_time<l.CAPTURE*0.5,"leaving the ring costs progress")
	for phase in 3:
		check(l.phase==phase and l.sector() in l.objective(),"direct objective is place name")
		if phase>0:
			if code=="okinawa" and phase==1:
				check(l.objectives[phase].label=="燃料库" and "燃料库" not in l.objective(),"fuel storage is optional")
			check(not l.committed and not l.reinforced and l.destinations.is_empty(),"fresh front")
			var target=l.spawn("rifle",false,l.zones[phase]+Vector3.RIGHT*67,0.0)
			l.hit([target.aim_point(),target],"gun",1,true)
			l.designated_hit([l.zones[phase]+Vector3.UP*45],"gun",1,false)
			check(not l.committed,"automatic air strikes and missed orders are not pilot credit")
			target=l.spawn("rifle",false,l.zones[phase]+Vector3.RIGHT*69,0.0)
			if phase==1:
				l.hit([target.aim_point(),target],"gun",0)
				check(l.committed and l.committed_by=="pilot","direct strike")
			else:
				l.designated_hit([target.aim_point(),target],"gun",1,true)
				check(l.committed and l.committed_by=="ground","ordered air support hits")
		clear_front(l)
		l.spawn("tank",true,l.zones[phase],0).post=phase
		l._progress(l.CAPTURE)
		check(l.phase==phase and not g.ops.done,"early control is not victory")
		finish_waves(l)
		if phase==0:
			rally(l,"infantry")
			check(not l.reinforced,"unchanged marker cannot count twice")
		var enemy=l.spawn("tank",false,l.zones[phase]+Vector3.RIGHT*92,PI)
		l.designated_hit([enemy.aim_point(),enemy],"shell",1,false)
		check(l.reinforced,"impact by the cruiser during counterattack")
		l._progress(l.HOLD)
	check(g.ops.done and l.phase==3 and l.wave_total==12 and l.results.count("taken")==3,"secure all three sectors after four pushes")
	g.japanese=true
	for preserved in [-1,0,2]:
		g.restart(false,false,code)
		l=g.land
		l._wave()
		for phase in 3:
			check("守住" in l.objective() and l.phase==phase,"defend the named sector")
			if phase==preserved: defend(l)
			else: breach(l)
			if phase<2:
				check(not g.ops.done and not g.f.mission_failed and l.capture_time==0 and l.push==1,"retreat or transfer to fresh sector without failing mission")
				check(l.pending_orders.is_empty() and l.destinations.is_empty() and not l.pending,"clear stale markers")
		if preserved<0:
			check(g.f.mission_failed and not g.ops.done and "全部失守" in g.f.reason,"only loss of all three fronts defeats defenders")
		else:
			check(not g.f.mission_failed and g.ops.done and l.results.count("held")==1,"surviving a single sector preserves the defense")
	g.restart(false,false,code)
	l=g.land
	l._wave()
	l.command("armor",l.zones[0])
	var rear_armor:=0
	var front_armor:=0
	for u in l.units:
		if u.friendly and u.kind=="tank":
			var before:Vector3=u.pos
			l._drive(u,0.1)
			if u.post>0 and before==u.pos: rear_armor+=1
			if u.post==0 and before!=u.pos: front_armor+=1
	check(rear_armor==4 and front_armor>0,"rear garrisons stay on station")
	# When no surviving ground unit can answer a rally, a last reserve
	# must still be able to march to the zone, never spawn on top of it.
	clear_front(l)
	l.committed=true
	l.reinforced=true
	l._count_forces()
	var before:int=l.units.size()
	check(l.command("infantry",l.zones[0]) and l.units.size()>before and not l.rally_reserve,"last formation can still answer")
	l._count_forces()
	check(l.defenders==0,"last formation enters from outside")
	before=l.units.size()
	l.command("infantry",l.zones[0])
	check(l.units.size()==before,"no duplicate reserves")
	g.japanese=false

func armor_checks():
	# A clear runway keeps line of sight identical for all target choices.
	var l=g.land
	for u in l.units: u.dead=true
	var gun=l.spawn("tank",true,l.point(140,90),0)
	var soldier=l.spawn("rifle",false,l.point(165,54),PI)
	var enemy=l.spawn("tank",false,l.point(140,-85),PI)
	var screen=l.spawn("tank",true,l.point(140,12),0)
	l._scan(gun)
	check(gun.target==enemy and not soldier.dead,"friendly armour prioritises a dangerous tank")
	gun.reload=0
	l._fire(gun,1.0)
	check(gun.reload==0,"hold when ally blocks shot")
	screen.dead=true
	l._fire(gun,1.0)
	check(gun.reload>0,"shoot as soon as line is clear")
	enemy.dead=true
	l._scan(gun)
	check(gun.target==soldier,"retarget after threat destroyed")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for code in ["iwo","okinawa"]:
		g.restart(false,true)
		var slot:=9 if code=="iwo" else 10
		check(g.ui.button_at(g.ui.button_rect(slot).get_center())==slot,"campaign hit area")
		key(KEY_6 if code=="iwo" else KEY_7)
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
		key(KEY_1)
		key(KEY_2)
		key(KEY_3)
		check(l.destinations.has("tank") and l.destinations.has("rifle") and l.fire_cd>0,"orders")
		check(not l.command("fire",l.zones[0]),"salvo cooldown")
		key(KEY_O)
		check(g.mode=="flying" and g.t==0,"orders do not advance time")
		for i in 630:
			l._salvos(D)
			g.war.step(D)
			l.forts.step(D)
			g.fx.step(D,g.ships,g.cam.position)
		check(l.broken>0 and l.objectives[0].dead and l.scars>0,"three naval shells hit beach positions")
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
		var pt:Vector3=l.point(140,-93) if code=="iwo" else l.point(16,261)
		var n:int=l.scars
		g.war.spawn("bomb",pt+Vector3.UP*120,Vector3.DOWN*107,0,6)
		for i in 90:
			g.war.step(D)
			l.forts.step(D)
		var y:float=terrain.height_at(pt)
		var crater:Array=terrain.trace(pt+Vector3.UP*8,pt-Vector3.UP*12)
		check(l.scars==n+1 and y<pt.y-3.6 and absf(crater[0].y-y)<0.02,"live bomb crater updates real collision")
		check(terrain.trace(pt-Vector3.UP*2-Vector3.RIGHT,pt-Vector3.UP*2+Vector3.RIGHT).is_empty(),"shot inside crater")
		var coast:Array=terrain.trace(l.center+Vector3(0,-0.57,1130),l.center+Vector3(0,-0.57,780))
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
		var ridge:Vector3=l.point(-478,582) if code=="iwo" else l.point(-30,-510)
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
