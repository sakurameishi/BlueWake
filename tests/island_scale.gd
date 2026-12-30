extends SceneTree
# Exercise the production layout and collision surfaces without starting an
# airborne sortie or relying on the camera's floating origin.
const Terrain=preload("res://island.gd")
const Forts=preload("res://fortifications.gd")
const Layout=preload("res://island_layout.gd")
const Map=preload("res://island_ops.gd")
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for code in ["iwo","okinawa"]:_check_island(code)
	print("ISLAND SCALE ",checks-failures," / ",checks)
	quit(0 if not failures else 1)

func expect(ok:bool,description:String):
	checks+=1
	if not ok:
		print("FAIL ",description)
		failures+=1

func _check_island(code:String):
	var l=Map.new()
	l.code=code
	l.terrain=Terrain.new()
	l.forts=Forts.new()
	l.add_child(l.terrain)
	l.add_child(l.forts)
	var t=l.terrain
	t.build(code,l.center)
	l.forts.setup(null,t)
	for v in Map.POSTS:l.zones.append(l.point(v.x,v.y))
	Layout.new().build(l)
	var area:=0
	for altitude in t._grid:
		if altitude>0:area+=1
	var sq_km:float=area*t.CELL*t.CELL*0.000001
	expect(sq_km>(42 if code=="okinawa" else 35),"nine times dry land")
	expect(t.CELL/t.DETAIL==2.0,"two metre terrain refinement")
	expect(t.outline.size()>=512 and t.outline[0].distance_to(t.outline[-1])<0.01,"closed shoreline")
	var shore:=true
	for v in t.outline:
		if absf(t.height_at(v))>0.05:shore=false
	expect(shore,"coast uses extended radius")
	expect(l.objectives.size()==9 and l.forts.sites.size()>1500,"three fortified lines")
	for i in 9:
		var position:Vector3=l.zones[i]
		expect(position.y>4 and position.distance_to(l.objectives[i].pos)<0.2,"objective "+str(i))
		var local:=0
		for s in l.forts.sites:
			if position.distance_to(s.pos)<230.0:local+=1
		expect(local>34,"defences "+str(i))
	var positions:=[Vector2(-1460,1746),Vector2(122,-2870)]
	var ridge:Vector2=positions[1 if code=="okinawa" else 0]
	expect(l.point(ridge.x,ridge.y).y>70,"mountain relief")
	_field(l)
	_damage(l)
	print(code," area ",snappedf(sq_km,0.01)," km2 sites ",l.forts.sites.size()," patches ",t._patches.size())
	l.free()

func _field(l):
	var t=l.terrain
	var level:=true
	var safe:=true
	for x in [284.0,320.0,356.0]:
		for z in range(-630,631,7):
			if absf(l.point(x,z).y-26)>0.001:level=false
	for x in range(245,396,5):
		for z in range(630,2001,10):
			if l.point(x,z).y>=26.0+(z-425)*0.062:safe=false
		for z in range(-1100,-629,10):
			if l.point(x,z).y>=36.0+(-z-630)*0.08:safe=false
	var hangars:=0
	var facilities:=0
	var service:Array[Dictionary]=[]
	var defences:=0
	var shelters:=0
	for site in l.forts.sites:
		var delta:Vector3=site.pos-l.center
		if absf(delta.x-320)<80 and absf(delta.z)<2000:safe=false
		if site.kind=="hangar" and absf(delta.x-320)<=240:hangars+=1
		if site.kind=="revetment":facilities+=1
		if site.kind=="airframe":service.append(site)
		if site.kind=="trench":defences+=1
		if site.kind=="post":shelters+=1
	expect(level,"runway grade")
	expect(defences>100 and shelters>120,"frontline earthworks and bivouacs")
	expect(service.size()==40,"dispersal stands")
	var conflict:=false
	for plane in service:
		var nearby:Array=l.forts._near(plane.bounds.position,plane.bounds.end)
		for i in nearby:
			if plane.id!=i and plane.bounds.intersects(l.forts.sites[i].bounds):
				conflict=true
				print("Site conflict ",plane.pos-l.center," ",l.forts.sites[i].kind)
	expect(not conflict,"parked aircraft clear of hangars, stores and fences")
	var parked:Dictionary=service[0]
	var fuselage:Vector3=parked.pos+Vector3.UP*1.5
	l.forts.blast(fuselage,4,1.8)
	expect(parked.dead and parked.parts[1].dead and parked.parts[2].dead,"wings collapse with fuselage")
	expect(safe,"clear thresholds and approach")
	expect(hangars==12 and facilities>=35,"hangars and revetments")
	var tower:Dictionary=l.objectives[4]
	expect(tower.kind=="tower","airfield control tower")
	var top:Vector3=tower.pos+Vector3.UP*29
	var hit:Array=l.forts.trace(top,tower.pos)
	expect(hit.size()==3 and hit[1].id==tower.id,"tower hit")
	l.forts.blast(tower.pos,24.0,2.8)
	l.forts.step(0.04)
	expect(tower.dead and l.forts.trace(top,tower.pos).is_empty(),"unsupported cabin collapses")
	var apron:Vector3=l.point(412,336)
	var centre:Vector3=l.point(320,0)
	var edge:Vector3=l.point(356,-630)
	for p in [apron,centre,edge]:t.crater(p,15,4)
	expect(t.height_at(centre)<22.1 and t.height_at(edge)<22.1,"pavement crater")
	var old:float=t.height_at(apron)
	t.repair_strip()
	expect(absf(old-t.height_at(apron))<0.001 and old<23,"repair preserves apron damage")
	for p in [centre,edge]:
		var contact:Array=t.trace(p+Vector3.UP*10,p-Vector3.UP*10)
		expect(not contact.is_empty() and absf(contact[0].y-26)<0.001,"repaired runway collision")

func _damage(l):
	var t=l.terrain
	var rng:=RandomNumberGenerator.new()
	rng.seed=3527
	var hits:=0
	var points:Array[Vector3]=[]
	for i in 108:
		var offset:=Vector3(rng.randf_range(-120,120),0,rng.randf_range(-145,145))
		var p:Vector3=l.zones[i%9]+offset
		p.y=t.height_at(p)
		points.append(p)
		t.crater(p,3,0.8)
		var hit:Array=t.trace(p+Vector3.UP*4,p-Vector3.UP*6)
		if not hit.is_empty() and hit[0].y<p.y-0.2 and absf(hit[0].y-t.height_at(p))<0.02:hits+=1
	expect(hits==points.size(),"tank craters align with collision")
	var before:int=t._patches.size()
	for p in points:t.crater(p,3,0.8)
	expect(t._patches.size()==before,"repeat hits reuse fine grid")
	# On a clipped segment the fine-grid traversal is a reference for
	# accelerated tests against the original planar triangles.
	var same:=true
	for i in points.size():
		var a:Vector3=points[i]+Vector3.UP*0.7
		var b:Vector3=points[(i+9)%points.size()]+Vector3.UP*0.8
		var x:float=(a.x-l.center.x-t.LEFT)/t.CELL
		var z:float=(a.z-l.center.z-t.NORTH)/t.CELL
		var ref:Array=t._trace_surface(a,b,0.0,x,z,(b.x-a.x)/t.CELL,(b.z-a.z)/t.CELL,0,1,t.DETAIL)
		var actual:Array=t.trace(a,b)
		if actual.size()!=ref.size() or (not ref.is_empty() and ref[0].distance_to(actual[0])>0.01):same=false
	expect(same,"coarse culling retains first contact")
