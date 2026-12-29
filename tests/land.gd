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
		check(l.transports.size()==3 and l.transports[0].cargo.size()==6,"embarked infantry")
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
	for code in g.Ops.IDS:
		g.restart(false,false,code)
		check(g.land==null and g.ops.id==code and g.f.ammo.torpedo==1,"isolation "+code)
	g.restart(true)
	check(g.land==null and g.practice,"training isolation")
	g.queue_free()
	await process_frame
	print("LAND ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)
