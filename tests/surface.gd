extends SceneTree
# Headless checks for simultaneous opposing formations, map and weapon limits.
const Game=preload("res://game.gd")
const DT=1.0/60.0
var g
var total:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	total+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func check_page(expected:Array):
	await draw()
	check(g.hangar.slots()==expected,"Only visible hangar slots "+str(expected))
	for i in expected:
		var r:Rect2=g.ui.button_rect(i)
		check(r.has_area() and g.ui.button_at(r.get_center())==i,"hangar slot "+str(i))

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	await check_page([20,21,22,6])
	g.hangar.activate(21)
	await check_page([5,12,27])
	g.hangar.back()
	g.hangar.activate(20)
	await check_page([23,24,32,11,31,27])
	g.hangar.activate(23)
	await check_page([0,1,2,3,4,27])
	g.hangar.activate(4)
	await check_page([28,7,27])
	g.hangar.activate(28)
	check(g.ops.id=="fleet" and g.mode=="flying","fifth mission")
	for jp in [false,true]:
		g.japanese=jp
		seed(271)
		g.restart(false,false,"fleet")
		await engagement()
	g.restart(false)
	check(g.fleet==null and g.ships.size()==6,"legacy strike untouched")
	g.restart(true)
	check(g.fleet==null and g.ships.size()==1,"no crossfire in training")
	g.queue_free()
	await process_frame
	print("SURFACE ",total-failures," / ",total)
	quit(int(failures>0))

func engagement():
	var fleet=g.fleet
	check(g.ships.size()==14 and fleet.afloat(true)==7 and fleet.afloat(false)==7,"two battle groups")
	for s in g.ships:
		check(s.model._ally==(s.friendly!=g.japanese) and s.home_deck==(s==g.home),"team and deck "+s.label)
	var bb=fleet.guard
	var initial:Vector3=bb.pos-g.home.pos
	for i in 180: g.simulate(DT)
	check((bb.pos-g.home.pos).distance_to(initial)<0.1 and g.war.shots.is_empty(),"no battles while waiting for launch")
	# Isolate surface combat so aircraft shots cannot satisfy any assertion.
	for a in g.planes: a.gone=true
	g.flagship.reserve=0
	g.combat=true
	var min_ratio:=INF
	var obstacle:=false
	var wrong_team:=false
	var flight_path:=false
	var trail:=false
	var has_fire:=false
	var live_fish:=false
	var heard:={}
	var max_turn:=0.0
	g.sound.toggle()
	for i in 7200:
		g.simulate(DT)
		if i%60==0:
			for a in g.ships.size():
				var ship=g.ships[a]
				if ship.sinking: continue
				if ship.surface_id>=0 and g.ships[ship.surface_id].friendly==ship.friendly: wrong_team=true
				for j in range(a):
					var other=g.ships[j]
					if other.sinking: continue
					var sep:float=other.pos.distance_to(ship.pos)
					min_ratio=minf(min_ratio,sep/(0.5*(other.length+ship.length)))
					if sep<ship.beam+other.beam: obstacle=true
				if ship.fire>0 or ship.flood>0: has_fire=true
			if not bb.sinking: max_turn=maxf(max_turn,absf(bb.course.z.angle_to(Vector3.BACK)))
			for shot in g.war.shots:
				if not shot.get("marine",false): continue
				if shot.k=="shell" and shot.pos.y>20: flight_path=true
				if shot.k=="torpedo" and shot.wet and shot.travel>170: trail=true
			await process_frame
		for event in g.sound._pending: heard[event.key]=true
		g.sound.field(g,DT)
		if i%120==0 and not live_fish and trail:
			g.open_chart()
			await draw()
			check(g.chart._friendly_count==fleet.afloat(true) and g.chart._enemy_count==fleet.afloat(false),"both sides on tactical map")
			check(g.chart.target_at(g.chart.map_point(bb.pos))!=bb,"cannot target friendly capital ship")
			g.close_chart()
			live_fish=true
	g.sound.toggle()
	print("surface ",g.japanese," salvos ",fleet.salvos," fish ",fleet.fish," hits ",fleet.hits," torpedo contacts ",fleet.torpedo_hits," evasion ",fleet.dodges," min separation ratio ",min_ratio," live ",fleet.afloat(true),"/",fleet.afloat(false)," heard ",heard.keys())
	check(g.home.course.is_equal_approx(Basis.IDENTITY) and max_turn>0.3,"screen turns while flight deck holds course")
	check(not obstacle and not wrong_team,"no overlap or same-team targeting")
	check(heard.has("heavy") and heard.has("launch") and heard.has("splash") and heard.has("boom"),"battle sound events")
	check(flight_path and fleet.salvos[0]>0 and fleet.salvos[1]>0,"opposing artillery salvos in flight")
	check(trail and live_fish and fleet.fish[0]>=3 and fleet.fish[1]>=3,"torpedo spreads from both sides")
	check(fleet.dodges[0]>0 and fleet.dodges[1]>0,"evasive action")
	check(fleet.torpedo_hits[0]+fleet.torpedo_hits[1]>0,"a live torpedo connected")
	check(fleet.hits[0]>0 and fleet.hits[1]>0 and has_fire,"real damage both ways")
	check(g.war.allied_hits==0,"surface hits not credited to air wing")
	check(g.chart._tracks.has(g.home) and g.chart._tracks[g.home].size()==12,"track history capped")
	check(g.f.state!="dead" and not g.ops.done,"screen losses are not a mission result")
	var dd=g.ships[-1]
	dd.parts.guns=0.0
	dd.parts.magazine=0.0
	dd.tubes_cd=-1.0
	dd.gun_clock=-1.0
	var before:int=g.war.shots.size()
	fleet.fire(dd)
	check(g.war.shots.size()==before,"destroyed batteries and magazine disable firing")
	g.ship_down(bb)
	check(not g.f.mission_failed,"escort loss is survivable")
	g.ops.stage=g.ops.STAGES
	g.ship_down(g.flagship)
	check(g.ops.done and g.selected==g.home,"flagship defeat sets optional return destination")
	g.ship_down(g.home)
	check(g.f.mission_failed,"carrier loss still fatal")
