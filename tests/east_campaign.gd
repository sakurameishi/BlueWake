extends SceneTree
const Game=preload("res://game.gd")
const Armor=preload("res://armor.gd")
const East=preload("res://east_layout.gd")
var g
var failed:=0
var checks:=0
const DT=1.0/60

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",note)

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func field(code:String,de:bool):
	var h=g.hangar
	h.activate(h.DEPLOY)
	h.activate(h.EAST)
	check(h.slots()==[13,14,27],"Eastern selection")
	await draw()
	h.activate(13 if code=="seelow" else 14)
	if g.japanese!=de:h.activate(7)
	await draw()
	check(g.record_id(code)==("de_" if de else "su_")+code,"separate record")
	h.activate(h.START)
	check(g.mode=="bay" and g.bay.options.slice(0,3)==Armor.EAST_ROSTERS[int(de)],"authentic roster")
	check(g.bay.index==0,"medium tank default")
	g.bay.select_plane(2)
	check(g.bay.index==0,"no naval variant")
	g.bay.select_plane(1)
	check(g.bay.options[g.bay.index]=="air" and g.bay.plane==1,"field attack aircraft")
	g.bay.select(0)
	await draw()
	g.bay.launch()
	var l=g.land
	var v=g.armor
	check(g.mode=="flying" and l.east and v.u.vehicle==("pz4" if de else "t3485"),"deploy first slot")
	check(g.home==g.fields[int(de)] and g.ships.is_empty() and g.fields.size()==2 and not g.sky.ocean.visible,"no carrier or ocean")
	var start:Vector3=v.u.pos
	check(not l.terrain.blocked(start) and not l.forts.obstructed(start,1.2),"spawn clear")
	check(start.distance_to(l.zones[8 if de else 0])<100,"land base")
	for i in 90:v.move(DT,1,0,false,false)
	check(start.distance_to(v.u.pos)>1.0,"clear route for driver "+code+str(de))
	g.look(0)
	await draw()
	g.pause_game()
	await draw()
	g.resume_game()
	g.open_chart()
	await draw()
	var c=g.chart
	for i in 9:
		check(c.AREA.has_point(c.map_point(l.zones[i])),"visible post")
		check(c._ground(c.map_point(l.zones[i])).distance_to(l.zones[i])<0.02,"metric map projection")
	c.click(c._cards[3].get_center())
	for i in 3:
		c.click(c.button_rect(i).get_center())
		check(l.order_name(3)==l.front.ORDERS[c.ORDERS[i]],"chart task "+str(i))
	c.map_zoom(true)
	await draw()
	c.key(KEY_V)
	await draw()
	c.key(KEY_V)
	g.close_chart()
	check(g.mode=="flying","return to ground")
	check(v.shoot("ap"),"gun loaded")
	for i in 150:g.simulate(DT)
	check(l.clock>2 and is_zero_approx(g.f.rpm),"land simulation")
	var fort
	for site in l.forts.sites:
		if site.kind==("tenement" if code=="berlin" else "farm"):
			fort=site
			break
	check(fort!=null,"period buildings")
	if fort!=null:
		var part:Dictionary=fort.parts[0]
		var at:Vector3=fort.frame*part.bounds.get_center()
		var end:Vector3=fort.frame.basis.z*1.25
		var strike:Array=l.forts.trace(at+end,at-end)
		check(strike.size()==3,"masonry stops fire")
		if strike.size()==3:
			l.forts.blast(at,2.1,1.7,strike)
			l.forts.step(DT)
			check(part.dead and not fort.dead and l.forts.trace(at+end,at-end).is_empty(),"breach and partial collapse")
	var p:Vector3=l.zones[5]
	l.terrain.crater(p,6,1.9)
	check(l.terrain.height_at(p)<p.y-0.4,"deformable terrain")
	if code=="berlin":
		check(not East.blocked(code,East.BRIDGE) and East.blocked(code,Vector2(-264,-495)),"bridge passable and Spree blocked")
		check(not l.forts.trace(l.point(-98,0)+Vector3.UP,l.point(-12,0)+Vector3.UP).is_empty(),"Reichstag blocks shell")
	v.u.dead=true
	v.wreck_time=3
	g.simulate(DT)
	check(g.mode=="bay" and g.bay.retry,"reserve opens")
	g.bay.select(2)
	g.bay.launch()
	v=g.armor
	check(l==g.land and g.reserves==1 and l.clock>2 and v.u.vehicle==("stug3" if de else "isu152"),"replace without reset")
	v.steer_sight(Vector2(1,0))
	for i in 100:v.aim(DT)
	check(absf(v.u.mount.rotation.y)<=Armor.traverse(v.u.vehicle)+0.001,"fixed traverse")
	await draw()
	l._finish(not de)
	g.simulate(DT)
	check(g.mode=="clear" and not g.navigate and g.ops.stars>0,"land-only debrief")
	await draw()
	g.choose(1)
	check(g.mode=="hangar" and g.sky.ocean.visible and is_instance_valid(g.home),"restore Pacific")
	await draw()
	print("FIELD ",code," defender=",de," checks=",checks," failures=",failed)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=false
	for id in ["seelow","berlin"]:
		for defender in [false,true]:
			await field(id,defender)
	g.queue_free()
	await process_frame
	print("EAST CAMPAIGN ",checks-failed," / ",checks)
	quit(int(failed>0))

