extends SceneTree
const Game=preload("res://game.gd")
var checks:=0
var failed:=0
var g
var l
var f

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

func street():
	var doors:=0
	var front
	for s in f.sites:
		if s.kind=="archway":
			var a:Vector3=s.frame*Vector3(0,1,6.97)
			var b:Vector3=s.frame*Vector3(0,1,-6.97)
			if f.trace(a,b).is_empty() and f.trace(b,a).is_empty():doors+=1
		if s.kind=="tenement" and s.has("batch") and front==null:front=s
	check(doors>=35,"clear through passages "+str(doors))
	check(front!=null,"shared tenement mesh")
	var part=front.parts[0]
	var p:Vector3=front.frame*part.bounds.get_center()
	f.blast(p,.6,1.25,[p,front,part])
	for i in 8:f.step(.016)
	check(part.dead and not front.dead,"one damaged bay leaves the rest intact")
	check(not front.has("batch") and front.node.visible,"damaged facade detached and rebuilt")
	check(f.rubble_speed(front.pos)<1.0,"masonry slows movement")
	f.blast(front.pos+Vector3.UP*4,27,12.)
	for i in 10:f.step(.016)
	check(front.dead,"structural collapse")
	check(front.parts.all(func(x):return x.dead),"no hanging roof or lintel")
	check(f.rubble_speed(front.pos)<.6,"wreck slows movement")

func breach():
	var s=f.sites[0]
	var a:Vector3=s.frame*Vector3(-65,3,-45)
	var b:Vector3=s.frame*Vector3(-12,3,-45)
	var first=f.trace(a,b)
	check(first.size()==3 and first[1].id==0,"monument surface hit")
	if first.size()!=3:return
	var pt:Vector3=first[0]+(b-a).normalized()*2.1
	check(l.terrain.blocked(pt),"unbroken parliament solid")
	f.blast(first[0],1.,.05,first)
	check(first[2].hp==first[2].max_hp,"light fire cannot demolish the Reichstag")
	f.blast(first[0],1.,2.,first)
	var next=f.trace(a,b)
	check(next.size()==3 and next[0].distance_to(first[0])>2.1,"shot through hole reaches deeper wall")
	check(not l.terrain.blocked(pt),"breach permits passage")
	var c=first[2]
	var ground:float=c.anchor.y
	l.terrain.crater(c.anchor,11.,2.35)
	check(c.pile.get_instance_transform(c.slot).origin.y<ground-1.,"rubble settles into newly excavated crater")
	var street=l.terrain.get_node("Spreebogen")
	var pixel:=Vector2i((Vector2(c.anchor.x-l.center.x,c.anchor.z-l.center.z)-street.STREET_MIN)/street.SAMPLE)
	check(street._holes.get_pixelv(pixel).r>.95,"crater removes street dressing")
	check(street._holes.get_pixelv(pixel+Vector2i(13,0)).r<.01,"nearby intact road remains")
	check(f.monuments.blocks[0].fall<0 and f.rubble_speed(pt)<.5,"first hit makes a breach, not full demolition")

func collapse():
	var zones=l.zones.duplicate(true)
	var m=f.monuments
	check(m.blocks.size()==6,"six physical landmarks")
	for block in m.blocks.values():
		var label:String=f.sites[block.id].label
		check(block.draw.size()>0 and block.draw.all(func(x):return x.visible),label+" intact")
		for cell in block.cells.values():
			if block.fall>=0:break
			if cell.dead:continue
			var point:Vector3=block.frame*cell.bounds.get_center()
			f.blast(point,13.,2.9)
		check(block.fall==0.0,label+" load failed")
		f.step(.36)
		check(block.draw[0].visible and block.draw[0].transform!=Transform3D.IDENTITY,label+" animated")
		for j in 40:f.step(.0625)
		check(block.draw.all(func(x):return not x.visible),label+" gone")
		check(block.sites.all(func(i):return f.sites[i].dead),label+" shared volumes gone")
		check(block.lost==block.cells.size(),label+" structural failure")
		var pt:Vector3=block.frame*Vector3(0,1,0)
		check(f.rubble_speed(pt)<.5 and not m.blocked(pt),label+" footprint opened with penalty")
	check(m.destroyed==6 and m.falling.is_empty(),"one completion per landmark")
	check(zones==l.zones and zones.size()==9,"sector capture positions stay")
	var found:=false
	for site in f.sites:
		if site.kind!="heap" or site.dead:continue
		var point:Vector3=site.bounds.get_center()
		if not f.obstructed(point,.05):continue
		var hit=f.trace(point+Vector3.UP*4.,point)
		if hit.size()!=3 or hit[1].id!=site.id:continue
		f.blast(hit[0],.95,1.,hit)
		if site.dead and not f.obstructed(point,.05):
			found=true
			break
	check(found,"second shot clears a tall heap")
	check(f._debris.size()<=24,"bounded fragments")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.restart(false,false,"berlin")
	l=g.land
	f=l.forts
	street()
	breach()
	collapse()
	g.restart(false,false,"seelow")
	check(g.land.forts.monuments==null and g.land.forts.rubble_speed(g.land.zones[0])==1.0,"Berlin rules scoped")
	g.queue_free()
	await process_frame
	print("BERLIN COLLAPSE ",checks-failed," / ",checks)
	quit(int(failed>0))
