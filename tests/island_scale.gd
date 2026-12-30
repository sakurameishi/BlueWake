extends SceneTree
# Terrain-only regression. The rendered mesh, bombing queries, runway
# landing plane and repair all use the exact same rotated local frame.
const Terrain=preload("res://island.gd")
const Map=preload("res://theatre.gd")
const Survey=preload("res://iwo_survey.gd")
const CENTRE:=Vector3(870,0,-12410)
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

func _point(v:Vector2)->Vector3:
	return CENTRE+Vector3(v.x,0,v.y)

func _check_island(code:String):
	var t:=Terrain.new()
	t.build(code,CENTRE)
	var area:=0
	var peak:=0.0
	for altitude in t._grid:
		if altitude>0:area+=1
		peak=maxf(peak,altitude)
	var sq_km:float=area*t.CELL*t.CELL*0.000001
	if code=="iwo":
		expect(absf(sq_km-18.648)<0.03,"measured coastline area")
		expect(peak>162.0 and peak<173,"Suribachi summit")
		var crater:=_point(Survey.local(Survey.PLACES.suribachi_crater,1.0))
		expect(t.height_at(crater)<peak-45 and t.height_at(crater)>74,"Suribachi inner bowl")
		for key in ["hill382","hill362A","hill362B","hill362C"]:
			expect(t.height_at(_point(Survey.local(Survey.PLACES[key],1.0)))>92.0,key)
		for p in Survey.path(Survey.COAST,1.0):
			var nearest:=INF
			for q:Vector3 in t.outline:nearest=minf(nearest,q.distance_to(_point(p)))
			expect(nearest<22.0,"coast at "+str(p))
	else:
		expect(sq_km>27.0 and sq_km<31.0,"compressed Okinawa sector")
		var ford:=t.height_at(_point(Vector2(-1510,-2490)))
		expect(ford>1.5 and ford<16,"Bishi ford")
		expect(t.height_at(_point(Vector2(-1350,1970)))>88,"Shuri heights")
	expect(t.CELL/t.DETAIL==2.0,"two metre terrain refinement")
	expect(t.outline.size()>=512 and t.outline[0].distance_to(t.outline[-1])<0.01,"closed shoreline")
	var shore:=true
	for v in t.outline:
		if absf(t.height_at(v))>0.05:shore=false
	expect(shore,"coast mesh and waterline agree")
	for v:Vector2 in Map.posts(code):expect(t.height_at(_point(v))>3.0,"ground post "+str(v))
	for shore_point in Map.beaches(code):
		var p:Vector2=shore_point[0]
		var inland:Vector2=shore_point[1]
		expect(t.height_at(_point(p+inland*85))>0.6 and t.height_at(_point(p-inland*85))<0,"beach "+str(p))
	var max_grade:=0.0
	var worst:=Vector2.ZERO
	var dry:=true
	for line:PackedVector2Array in Map.lines(code):
		var last:=t.height_at(_point(line[0]))
		for i in range(1,line.size()):
			var n:=maxi(1,ceili(line[i-1].distance_to(line[i])/9.0))
			for j in range(1,n+1):
				var p:=line[i-1].lerp(line[i],float(j)/n)
				var cur:=t.height_at(_point(p))
				var grade:=absf(last-cur)*n/line[i-1].distance_to(line[i])
				if grade>max_grade:
					max_grade=grade
					worst=p
				dry=dry and cur>0.15
				last=cur
	expect(dry,"no road crosses open water")
	expect(max_grade<0.45,"tracked vehicle route grade "+str(worst))
	var fields:=Map.fields(code)
	expect(fields.size()==2,"operational fields")
	for f in fields:_field(t,f,fields[1] if f.index==fields[0].index else fields[0])
	_damage(t,Map.posts(code))
	print(code," area ",snappedf(sq_km,0.001)," km2 peak ",snappedf(peak,0.1)," m max grade ",snappedf(max_grade,0.01)," at ",worst," patches ",t._patches.size())
	t.free()

func _on_runway(f:Dictionary,x:float,z:float)->Vector3:
	return CENTRE+f.center+Vector3(x,0,z).rotated(Vector3.UP,-f.heading)

func _field(t,f:Dictionary,other:Dictionary):
	var level:=true
	var safe:=true
	var near:=0.0
	for x:float in [-f.half_width,0.0,f.half_width]:
		for i in 321:
			var p:=_on_runway(f,x,f.half_length*(float(i)/160-1.0))
			near=maxf(near,absf(t.height_at(p)-p.y))
			if absf(t.height_at(p)-p.y)>0.001:level=false
	expect(level,"runway "+str(f.index)+" grade error "+str(near))
	for x in range(-80,81,5):
		for z in range(0,1801,8):
			for sign_z in [-1,1]:
				var p:=_on_runway(f,x,sign_z*(f.half_length+z))
				if t.height_at(p)>=p.y+(z+205)*0.062:safe=false
	expect(safe,"both approaches clear "+str(f.index))
	for loc:Vector2 in f.hangars:
		var p:=_on_runway(f,loc.x,loc.y)
		expect(absf(t.height_at(p)-p.y)<0.01,"hangar cut "+str(loc))
	var apron:=_on_runway(f,112,313)
	var centre:=_on_runway(f,0,0)
	var edge:=_on_runway(f,f.half_width,-f.half_length)
	var second:=_on_runway(other,0,0)
	for p in [apron,centre,edge,second]:t.crater(p,15,4)
	expect(t.height_at(centre)<centre.y-3.9 and t.height_at(edge)<edge.y-3.9,"pavement crater")
	var old:float=t.height_at(apron)
	var damaged:float=t.height_at(second)
	t.repair_strip(f.index)
	expect(absf(old-t.height_at(apron))<0.001 and old<apron.y-3,"preserve apron")
	expect(absf(damaged-t.height_at(second))<0.001 and damaged<second.y-3,"independent repairs")
	for p in [centre,edge]:
		var contact:Array=t.trace(p+Vector3.UP*10,p-Vector3.UP*10)
		expect(not contact.is_empty() and absf(contact[0].y-p.y)<0.001,"repaired runway collision")
	t.repair_strip(other.index)

func _damage(t,posts:Array):
	var rng:=RandomNumberGenerator.new()
	rng.seed=3527
	var hits:=0
	var points:Array[Vector3]=[]
	for i in 108:
		var offset:=Vector3(rng.randf_range(-120,120),0,rng.randf_range(-145,145))
		var p:Vector3=_point(posts[i%posts.size()])+offset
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
		var b:Vector3=points[(i+posts.size())%points.size()]+Vector3.UP*0.8
		var x:float=(a.x-CENTRE.x-t.LEFT)/t.CELL
		var z:float=(a.z-CENTRE.z-t.NORTH)/t.CELL
		var ref:Array=t._trace_surface(a,b,0.0,x,z,(b.x-a.x)/t.CELL,(b.z-a.z)/t.CELL,0,1,t.DETAIL)
		var actual:Array=t.trace(a,b)
		if actual.size()!=ref.size() or (not ref.is_empty() and ref[0].distance_to(actual[0])>0.01):same=false
	expect(same,"coarse culling retains first contact")
