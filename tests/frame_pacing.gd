extends SceneTree
const Game=preload("res://game.gd")
var g
var failed:=0
var checks:=0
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
func trial(code:String):
	g.restart(false,false,code)
	for design in g.Flight.VARIANTS.size():
		check(g.Frame.ready_for_launch(g.japanese,design),"all selectable aircraft ready before deck service")
	check(g.planes.is_empty(),"prebuilding models does not launch AI")
	check(g.Frame.ready_for_launch(false,0) and g.Frame.ready_for_launch(true,0),"both takeoff models already in cache")
	var l=g.land
	var f=g.fields[0]
	l.transports.clear()
	l._next_cleanup=9999.0
	l._next_check=9999.0
	l.front.next=9999.0
	l.wave_ready=true
	var shots:=0
	var mismatches:=0
	var blocked:=0
	for u in l.units:
		for v in l.units:
			if u.us==v.us or v.kind=="landing" or u.kind=="landing":continue
			if u.pos.distance_squared_to(v.pos)>600*600:continue
			var a:Vector3=u.aim_point()
			var b:Vector3=v.aim_point()
			var hidden:bool=not l.terrain.trace(a,b).is_empty() or not l.forts.trace(a,b).is_empty()
			if l._screened(a,b)!=hidden:mismatches+=1
			shots+=1
			if hidden:blocked+=1
	print("LOS ",code," pairs ",shots," hidden ",blocked," disagreements ",mismatches)
	check(mismatches==0 and shots>0 and blocked>0 and shots>blocked,"terrain rejection agrees with the reference ray")
	for u in l.units:u.dead=true
	l._cleanup()
	l._index_units()
	l._next_cleanup=9999.0
	var h:float=f.heading
	var near:=[]
	var far:=[]
	for i in 90:
		near.append(l.spawn("rifle",true,f.world(Vector3(i*0.5-22,0,25)),h))
		far.append(l.spawn("rifle",true,f.world(Vector3(i*0.5-22,0,-25)),h))
	var player=l.spawn("tank",true,f.world(Vector3(0,0,10)),h)
	g.f.p=f.world(Vector3(0,0,1100))
	l.driver=player
	l._index_units()
	var bucket_members:=0
	for group in l._groups:bucket_members+=group.size()
	check(bucket_members==l.units.size(),"cleanup and spawn retained exactly one schedule entry per unit")
	for rate:int in [60,30,20,10]:
		var count:={}
		var base_tick:int=l.tick
		player.reload=120
		for i in range(rate*9/5):
			var slice:=1.0/rate
			l.step(slice)
			for u in near+far:
				if l._last_tick.get(u.serial,-1)==l.clock:count[u.serial]=count.get(u.serial,0)+1
		check(l.tick-base_tick==18,"all 18 cycles at "+str(rate))
		var n:=[]
		var d:=[]
		for u in near:n.append(count.get(u.serial,0))
		for u in far:d.append(count.get(u.serial,0))
		print(code," ",rate,"Hz body ticks near ",[n.min(),n.max()]," far ",[d.min(),d.max()]," player elapsed ",120-player.reload)
		check(n.min()==18 and n.max()==18,"near 10 Hz at "+str(rate))
		check(d.min()==6 and d.max()==6,"distant 3.333 Hz at "+str(rate))
		check(not l._last_tick.has(player.serial) and absf(player.reload-118.2)<0.00001,"driver stays on real frame clock")
func batches():
	var field:=Node3D.new()
	root.add_child(field)
	var models=preload("res://ground_models.gd").new()
	var actors:=[]
	for mg in [false,true]:
		for i in 37:
			var actor=models.build("rifle",true,mg,"",field)
			actor.position=Vector3(0,0,i*50)
			field.add_child(actor)
			actors.append(actor)
		var key:="rifle_US_MG" if mg else "rifle_US"
		var group=models._companies[key]
		group.draw_people(Vector3.ZERO)
		check(group._body.visible_instance_count==8 and group._distant.visible_instance_count==16,"near and distant bands")
		check(group._left.visible_instance_count==8 and group._right.visible_instance_count==8,"both legs follow body")
		if mg:check(group._gun.visible_instance_count==8,"attached weapon")
		group.draw_people(Vector3(0,0,950))
		check(group._body.visible_instance_count==15 and group._distant.visible_instance_count==22,"camera crossing both bands")
		actors[-1].free()
		actors[-2].queue_free()
		actors[-3].hide()
		group.draw_people(Vector3(0,0,1800))
		check(group._body.visible_instance_count==5 and group._members.size()==35,"no ghosts on reinforcement or casualty")
	field.free()
func adaptive():
	var sun=g.sky.get_node("Trade wind sun")
	g.sky.reset_budget()
	g.sky.monitor(false)
	g.sky.assess(0.08)
	check(not g.sky.economy,"one delayed frame does not change rendering")
	for i in 24:g.sky.assess(0.03)
	check(g.sky.economy and sun.directional_shadow_max_distance<200,"sustained load trims distant shadows")
	check(is_equal_approx(sun.directional_shadow_max_distance*sun.directional_shadow_split_1,40.7),"deck cascade does not shift")
	g.sky.monitor(true)
	check(root.scaling_3d_scale==1.0,"instruments stay native")
	for i in 100:g.sky.assess(0.015)
	check(g.sky.economy,"no oscillation after a brief improvement")
	for i in 360:g.sky.assess(0.015)
	check(not g.sky.economy and root.scaling_3d_scale==1.0 and is_equal_approx(sun.directional_shadow_max_distance,370.0),"sustained headroom restores settings")
	g.sky.reset_budget()

func run():
	batches()
	g=Game.new()
	g.sim_only=true
	g.headless=true
	root.add_child(g)
	adaptive()
	g.japanese=false
	g.low_spec=false
	for code in ["iwo","okinawa"]:
		trial(code)
		await process_frame
	g.queue_free()
	await process_frame
	print("FRAME PACING ",checks-failed," / ",checks)
	quit(int(failed>0))
