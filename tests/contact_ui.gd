extends SceneTree
const Game=preload("res://game.gd")
const Wire=preload("res://net_protocol.gd")
const Plan=preload("res://sandbox_plan.gd")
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

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func campaign(code:String,japanese:bool):
	g.japanese=japanese
	g.restart(false,false,code)
	var land=g.land
	var field=g.fields[0]
	for u in land.units:u.dead=true
	land._index_units()
	land.clock=15.0
	g.seconds=15.0
	var at:Vector3=field.world(Vector3(0,0,85))
	var post:int=land._nearest(at)
	var scout=land.spawn("rifle",not japanese,at,field.heading)
	var foe=land.spawn("tank",japanese,field.world(Vector3(0,0,-73)),field.heading+PI)
	var flak=land.spawn("aa",japanese,field.world(Vector3(28,0,-42)),field.heading)
	var reports=land.reports
	var names:Array=land.SECTORS[code]
	foe.encounter.observe(land.clock,scout.pos,false)
	foe.encounter.incoming(land.clock,1.0)
	reports.update(land)
	check(reports.mask==0,"enemy observation is private")
	land._scan(scout)
	reports.update(land)
	check(reports.level(post)==1 and reports.label(post)=="交战","own sector contact")
	scout.encounter.incoming(land.clock,1.0)
	reports.update(land)
	check(reports.level(post)==2 and reports.label(post)=="求援","incoming fire raises the flag")
	var before:int=g.ops.messages.size()
	g.ops.radio_left=1.0
	reports.callout(g,land.clock,names)
	check(g.ops.messages.size()==before,"do not interrupt another call")
	g.ops.radio_left=0.0
	reports.callout(g,land.clock,names)
	check(g.ops.messages.size()==before+1 and names[post] in g.ops.messages.back(),"regional support request")
	g.ops.radio_left=0.0
	reports.callout(g,land.clock+1.0,names)
	reports.callout(g,land.clock+81.0,names)
	check(g.ops.messages.size()==before+1,"one report per uninterrupted incident")
	land.locked=foe.aim_point()
	land.pending=false
	g.open_chart()
	await draw()
	check(g.chart._known.has(foe.serial) and not g.chart._known.has(flak.serial),"spotter shares confirmed armour only")
	check(g.chart._cursor_point()==land.locked,"visible target may be selected")
	land.forts.place("wall",field.world(Vector3.ZERO),-field.heading)
	land.clock+=0.9
	land._scan(scout)
	land.locked=foe.aim_point()
	await draw()
	check(not g.chart._known.has(foe.serial) and g.chart._cursor_point()!=land.locked,"no reticle or map marker behind wall")
	var point=g.chart.map_point(foe.pos)
	g.chart.click(point)
	check(land.locked!=foe.aim_point(),"no auto-snapping to hidden marker")
	g.f.state="air"
	g.f.p=field.world(Vector3(25,126,-27))
	land.clock+=0.9
	await draw()
	check(g.chart._known.has(foe.serial) and g.chart._known.has(flak.serial),"airborne pilot sights nearby defences")
	land.clock+=8.0
	reports.update(land)
	check(reports.mask==0,"expire unseen reports")
	scout.encounter.observe(land.clock,foe.aim_point(),true)
	scout.dead=true
	reports.update(land)
	check(reports.mask==0,"exclude dead reporters")
	g.close_chart()

func sandbox(code:String,team:int):
	var net=g.online
	var plan:=Plan.defaults()
	Plan.change_mode(plan,"fields")
	plan.map=code
	net.solo(plan,team)
	check(net.reports.mask==0 and net.state.get("contacts")==0,"new round begins clear")
	g.bay.select(0)
	g.bay.launch()
	for i in 12:net.tick(1.0/60,0,0,0,0,false,false,false,false)
	var room=net.solo_room
	var sim=room.ground
	var allies:=[]
	for u in sim.units:
		u.encounter.seen=-INF
		if u.kind!=0:continue
		if u.team==allies.size():allies.append(u)
	check(allies.size()==2,"two teams deployed")
	if allies.size()!=2:return
	for i in 2:
		var u=allies[i]
		u.aboard=false
		u.pos=sim.zones[8*i]
		u.encounter.observe(sim.elapsed,sim.zones[1],false)
		if i==1:u.encounter.incoming(sim.elapsed,1.1)
	var ours:int=(team+1)<<(team*16)
	var theirs:int=(2-team)<<((1-team)*16)
	check(Wire.contact_mask(sim,team)==ours and Wire.contact_mask(sim,1-team)==theirs,"server separates both observation channels")
	var packet:=Wire.frame_data(room,team)
	check(packet.contacts==ours and Wire.valid_world(packet,room.tick,"sandbox"),"only local contact field received")
	var copy:=packet.duplicate()
	for v in [-1,3,3<<16,1<<18,0.5]:
		copy.contacts=v
		check(not Wire.valid_world(copy,room.tick,"sandbox"),"reject malformed report")
	copy.erase("contacts")
	check(Wire.valid_world(copy,room.tick,"sandbox"),"legacy frame")
	room.elapsed=3.0
	g.ops.radio_left=0.0
	for i in 3:net.tick(1.0/60,0,0,0,0,false,false,false,false)
	check(net.reports.mask==ours and not (net.reports.mask&theirs),"solo play uses assigned side")
	check(g.ops.radio_left>0 and net._display.Sectors[code][team*8] in g.ops.messages.back(),"sandbox regional radio")
	await draw()
	net.roster=true
	await draw()
	var nodes:PackedVector2Array=net._display._nodes
	check(nodes.size()==9,"sector diagram")
	for i in nodes.size():
		for j in i:check(nodes[i].distance_to(nodes[j])>29,"readable diagram nodes")
	for i in 10:net.tick(1.0/60,0,0,0,0,false,false,false,false)
	check(g.ops.radio_left<6.0,"online radio times out independently")
	net._receive(copy)
	check(net.reports.mask==0,"legacy frame clears previous sectors")
	net.leave()
	await process_frame

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	for code in ["iwo","okinawa"]:
		await campaign(code,code=="okinawa")
		await sandbox(code,int(code=="okinawa"))
	g.queue_free()
	await process_frame
	print("CONTACT UI ",checks-failed," / ",checks)
	quit(int(failed>0))
