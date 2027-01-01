extends SceneTree
const Frame=preload("res://airframes.gd")
const Flight=preload("res://flight.gd")
var checks:=0
var failed:=0
var label:=""
var meshes:={}

func check(ok:bool,name:String):
	checks+=1
	if not ok:
		print("FAIL ",label," ",name)
		failed+=1

func create(de:bool,design:int,role:="player")->Frame:
	var plane:=Frame.new()
	plane.east=true
	plane.build(role,de,design)
	return plane

func check_stores(p:Frame):
	var loadout:={"rocket":4 if p.variant==1 and not p.japanese else 0,
		"bomb":4 if p.variant==1 else 0,"torpedo":0}
	for key in loadout:
		check(p._cargo[key].size()==loadout[key],"pylons "+key)
		while loadout[key]>0:
			p.pose(1,0.9,0,0,0,0,0,loadout,{})
			var n:int=loadout[key]
			var rack:Node3D=p._cargo[key][-n]
			var pos:=Flight.bomb_port(n) if key=="bomb" else p.rocket_port(n)+Vector3.BACK*0.983
			check(rack.visible and pos.is_equal_approx(rack.position),"attached at launch point "+key)
			loadout[key]-=1
			p.pose(1.01,0.9,0,0,0,0,0,loadout,{})
			check(not rack.visible,"vacated "+key)

func check_rig(p:Frame):
	p.pose(0.0,0,1,1,1,0,0,{}, {})
	check(p._hook==null and p._piston==null and p._brakes.is_empty(),"no carrier hook, hydraulics or dive brakes")
	check(p._props.size()==1 and p._props[0].visible and not p._discs[0].visible,"single parked prop")
	check(p._wheels.size()==3 and p._wheels[0].visible,"landing gear down")
	var y:float=p._wheels[0].position.y
	var f:=Flight.new()
	f.gear=1
	f.strut=Vector3(0.18,0.12,0.03)
	f.wheel_angle=Vector3(0.63,1.15,1.21)
	p.set_undercarriage(f)
	check(p._wheels[0].position.y>y and not p._wheels[0].basis.is_equal_approx(Basis.IDENTITY),"oleo travel & spin")
	f.gear=0.58
	p.set_undercarriage(f)
	var axle:Vector3=p._wheels[1].position
	if not p.japanese and p.variant==1:
		check(axle.z>Flight.AXLES[1].z+0.19,"Il-2 retracts into nacelles")
	elif p.japanese and p.variant==0:check(axle.x>Flight.AXLES[1].x+0.19,"Bf 109 retracts outward")
	else:check(axle.x<Flight.AXLES[1].x-0.19,"inward retraction")
	f.gear=0
	p.set_undercarriage(f)
	p.pose(0.1,1,0,0,0.7,1,1,{}, {})
	p.set_rudder(0.31)
	check(not p._wheels[0].visible and not p._props[0].visible and p._discs[0].visible,"airborne")
	check(not p._rudder.basis.is_equal_approx(Basis.IDENTITY),"rudder")
	for i in 2:
		check(p._ailerons[i].basis.z.y*(1 if i else -1)>0.1,"roll")
		check(p._elevators[i].basis.z.y>0.12 and p._flaps[i].basis.z.y< -0.12,"lift and flap")
	p.pose(0.2,0.7,0,0,0,0,0,{},{"left":0.4,"engine":0.1})
	check(p._damage.left.visible and not p._damage.right.visible and p._damage.engine.visible,"localized damage")

func sample(de:bool,design:int):
	label=("DE" if de else "SU")+str(design)
	var p:=create(de,design)
	var body:Mesh=p.get_node("airframe").mesh
	var span:float=[9.92,10.5][design] if de else [9.74,14.6][design]
	check(absf(body.get_aabb().size.x-span)<0.081,"wingspan")
	check(body.get_aabb().is_finite() and body.get_aabb().size.z>7.5,"fuselage")
	check(not meshes.has(body) and Frame.ready_for_launch(de,design,true),"unique and warm")
	meshes[body]=true
	var vertices:PackedVector3Array=body.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for s:float in [-1,1]:
		for j in 3:
			var port:=p.gun_port(s,j)
			var barrel:Mesh=body if port.x!=0 else p.get_node("spinner").mesh
			var local:Vector3=port if port.x!=0 else port-p.get_node("spinner").position
			var points:PackedVector3Array=barrel.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var hit:=false
			for v in points:
				if v.distance_to(local)<0.006:
					hit=true
					break
			check(hit,"flash and projectile at visible barrel")
	var wing:=create(de,design,"bomber" if design else "fighter")
	check(wing.get_node("airframe").mesh==body and wing._rudder!=p._rudder,"AI shares geometry, not poses")
	var older:=Frame.new()
	older.build("player",de,design)
	check(older.get_node("airframe").mesh!=body and older._hook!=null,"Pacific cache isolated")
	print(label," span ",body.get_aabb().size.x," points ",vertices.size())
	check_rig(p)
	check_stores(p)
	older.free()
	wing.free()
	p.free()

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for de in [false,true]:
		for design in 2:sample(de,design)
	print("EAST MODELS ",checks-failed," / ",checks)
	quit(int(failed>0))
