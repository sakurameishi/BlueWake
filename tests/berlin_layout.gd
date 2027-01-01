extends SceneTree
## Drive both directions through every Berlin edge with the real movement code.
const Game=preload("res://game.gd")
const East=preload("res://east_layout.gd")
var checks:=0
var failures:=0
var land

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		print("FAIL ",note)
		failures+=1

func travel(a:int,b:int,kind:String):
	var path:PackedVector3Array=land.front.links[a][b]
	var d:=path[1]-path[0]
	var actor=land.spawn(kind,a<b,path[0],atan2(d.x,-d.z))
	land.front.assign(actor,b,path,a)
	var clear:=true
	for tick in 3700:
		land.clock+=0.1
		land._drive(actor,0.1)
		actor.pose(land.terrain,0.1)
		if land.terrain.blocked(actor.pos):
			clear=false
			break
		if not land.front.march.has(actor.serial):break
	var msg:="%s %d -> %d at %s"%[kind,a,b,str(actor.pos-land.center)]
	check(clear,"water or landmark "+msg)
	check(actor.pos.distance_to(land.zones[b])<land.radius(),"arrival "+msg)
	actor.dead=true
	land.front.march.clear()

func run():
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=false
	g.japanese=false
	g.restart(false,false,"berlin")
	land=g.land
	g.combat=true
	g.f.p=land.zones[1]
	g.cam.position=g.f.p
	var counts:={}
	for s in land.forts.sites:counts[s.kind]=counts.get(s.kind,0)+1
	for k in ["factory","archway","wreck","masonry","tenement","ruin"]:
		check(counts.get(k,0)>=4,"missing "+k)
	check(East.physical_barrier("berlin",Vector2(-267,-712)),"harbour")
	check(East.physical_barrier("berlin",Vector2(-190,-9)),"cut in square")
	check(not East.physical_barrier("berlin",East.BRIDGE),"bridge deck")
	check(East.blocked("berlin",Vector2.ZERO) and not East.physical_barrier("berlin",Vector2.ZERO),"landmarks have a separate lifecycle")
	for row in East.at_sites("berlin"):
		var p:Vector3=land.point(row[1].x,row[1].y)
		check(not land.terrain.blocked(p) and not land.forts.obstructed(p,2.4),"position "+str(row[1]))
	for a in land.units:a.dead=true
	land._index_units()
	land.front.march.clear()
	for link in East.routes("berlin"):
		for kind in ["tank","rifle"]:
			travel(link[0],link[1],kind)
			travel(link[1],link[0],kind)
	g.queue_free()
	await process_frame
	print("BERLIN LAYOUT ",checks-failures," / ",checks)
	quit(1 if failures else 0)
