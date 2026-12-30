extends SceneTree
# Validate the actual combat layouts and airfield frames, including all
# static obstacles. A clean picture of the runway centre alone is not enough.
const Game=preload("res://game.gd")
const Theatre=preload("res://theatre.gd")
const Survey=preload("res://iwo_survey.gd")
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("_run")

func _run():
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for code in ["iwo","okinawa"]:
		g.restart(false,false,code)
		_audit(g,code)
		await process_frame
	g.free()
	print("THEATRE LAYOUT ",checks-failures," / ",checks)
	quit(1 if failures>0 else 0)

func expect(ok:bool,description:String):
	checks+=1
	if not ok:
		print("FAIL ",description)
		failures+=1

func _audit(g,code:String):
	var l=g.land
	var kinds:={}
	var wet:=0
	var hovering:=0
	var wrong_way:=0
	var bad_slope:=0
	var blocked:=0
	var taxi:=0
	var planned:=0
	var close:=[]
	var shelters:=[]
	if code=="iwo":
		for key in Survey.AIRSTRIPS:
			if not key.ends_with("_main"):close.append(Survey.path(Survey.AIRSTRIPS[key],1.0))
	for site:Dictionary in l.forts.sites:
		var p:Vector3=site.pos
		var h:float=l.terrain.height_at(p)
		var kind:String=site.kind
		kinds[kind]=kinds.get(kind,0)+1
		if h<=0 or p.y<0.65:wet+=1
		if p.y>h+0.8:hovering+=1
		if kind=="hangar":shelters.append(site)
		var offset:Vector3=p-l.center
		var q:=Vector2(offset.x,offset.z)
		var facing:Vector3=-site.frame.basis.z
		# Cave portals must open onto the exposed downhill side.
		if kind=="cave" and l.terrain.height_at(p+13*facing)>=l.terrain.height_at(p-13*facing):bad_slope+=1
		for pair in close:
			if q.distance_to(Geometry2D.get_closest_point_to_segment(q,pair[0],pair[1]))<29:taxi+=1
		for field in g.fields:
			var bounds:AABB=site.bounds
			var mid:Vector3=field.local(bounds.get_center()).abs()
			var radius:Vector3=(field.basis.x.abs()*bounds.size.x+field.basis.y.abs()*bounds.size.y+field.basis.z.abs()*bounds.size.z)*0.5
			var margin:=mid-radius
			if margin.x<field.half_width+12 and margin.z<field.half_length+95:blocked+=1
			if margin.x<78 and margin.z>=field.half_length+95 and margin.z<field.half_length+1500:
				if bounds.end.y>field.center.y+(margin.z-field.half_length+205)*0.062:blocked+=1
			var pos:Vector3=field.local(p)
			if absf(pos.x)<220 and absf(pos.z)<field.half_length and kind in ["hangar","airframe"]:
				if facing.dot(-signf(pos.x)*field.basis.x)<0.95:wrong_way+=1
	expect(g.fields.size()==2,code+" field count")
	for field in g.fields:
		var spec:Dictionary=Theatre.fields(code)[0 if field.index==2 else 1]
		expect(field.center.distance_to(spec.center+l.center)<0.01,"runway position")
		expect(absf(field.heading-spec.heading)<0.0001,"runway orientation")
		for point:Vector2 in field.hangars:
			planned+=1
			var pos:Vector3=field.world(Vector3(point.x,0,point.y))
			var found:=false
			for item:Dictionary in shelters:
				if item.pos.distance_to(pos)<0.12:found=true
			expect(found,code+" field "+str(field.index)+" hangar "+str(point))
	expect(l.objectives.size()==l.zones.size() and l.zones.size()==9,code+" sector count")
	var used:={}
	for i in l.objectives.size():
		var site:Dictionary=l.objectives[i]
		expect(not site.is_empty(),"objective "+str(i))
		if site.is_empty():continue
		expect(not used.has(site.id) and not site.dead and not site.parts.is_empty(),"distinct destructible objective")
		used[site.id]=true
		expect(site.pos.distance_to(l.zones[i])<=l.RADIUS,code+" strongpoint within capture area "+str(i))
		if i in [2,4]:expect(site.kind=="tower","airport control tower")
	expect(wet==0,"underwater structures "+str(wet))
	expect(hovering==0,"unsupported structures "+str(hovering))
	expect(blocked==0,"intrusions in landing corridor "+str(blocked))
	expect(taxi==0,"obstructions on auxiliary and unfinished strips "+str(taxi))
	expect(wrong_way==0,"hangars and parked planes face runway "+str(wrong_way))
	expect(bad_slope==0,"uphill cave portals "+str(bad_slope))
	expect(shelters.size()==planned and planned>=10,"all planned hangars")
	expect(kinds.get("airframe",0)>=planned,"parked aircraft")
	expect(kinds.get("obstacle",0)>=12,"landing defences")
	expect(kinds.get("trench",0)>=130 and kinds.get("revetment",0)>=65,"earthworks")
	expect(kinds.get("bunker",0)>=32 and kinds.get("cave",0)>=33,"strongpoints")
	if code=="iwo":
		expect(l.forts.sites.size()>=900 and kinds.get("tree",0)==0,"volcanic defence lines")
	else:
		expect(l.forts.sites.size()>=1450 and kinds.get("house",0)>=125,"villages and ridge lines")
	print(code," structures ",l.forts.sites.size()," by kind ",kinds," runway obstacles ",blocked)
	# Confirm that the first control tower and a parked plane have working
	# part-level collision and destruction after rotation into map space.
	for kind in ["tower","airframe"]:
		for site:Dictionary in l.forts.sites:
			if site.kind!=kind:continue
			var hit:Array=l.forts.trace(site.pos+Vector3.UP*34,site.pos)
			expect(hit.size()==3 and hit[1].id==site.id,"direct hit "+kind)
			l.forts.blast(site.pos+Vector3.UP*1.5,15,3.1)
			l.forts.step(0.04)
			expect(site.dead,"collapse "+kind)
			break

