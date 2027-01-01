extends SceneTree
const Guns=preload("res://tank_guns.gd")
const Models=preload("res://ground_models.gd")
const Armor=preload("res://armor.gd")
var checks:=0
var fails:=0

func check(value:bool,label:String):
	checks+=1
	if not value:
		print("FAIL ",label)
		fails+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for id in ["","tk94","m16","ta_se"]:
		var none:=Guns.new(id)
		check(none.stations.is_empty() and not none.fire(-1) and not none.fire(0),id+" no phantom port")
	for id in Guns.ROSTER:
		var g:=Guns.new(id)
		var a:=Armor.new(id)
		g.step(1.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,Vector3.FORWARD)
		check(g.fire(0) and g.stations[0].ammo==g.stations[0].capacity-1,id+" first gun")
		mounts(id,g,a)
		belts(id,g,a)
		cases(id,g,a)
	print("TANK GUNS ",checks-fails," / ",checks)
	quit(int(fails>0))

func mounts(id:String,g,a):
	var models:=Models.new()
	var spec:Dictionary=Armor.TYPES[id]
	var a0:=models.build("tank",spec.us,true,id)
	var a1:=models.build("tank",spec.us,false,id)
	var copy:=models.build("tank",spec.us,false,id)
	var at:=Vector3(-62,33,-180)
	var hull:=Basis(Vector3.UP,0.71)*Basis(Vector3.RIGHT,0.23)*Basis(Vector3.BACK,-0.31)
	a1.transform=Transform3D(hull,at)
	for turn:float in [-2.9,-0.58,0.0,0.51,3.05]:
		a1.get_node("Turret").rotation.y=turn
		a1.get_node("Turret/Gun").rotation.x=0.059
		g.step(2.5,a,at,hull,turn,0.059,-hull.z)
		for i in g.stations.size():
			var s:Dictionary=g.stations[i]
			var target:=Vector3.FORWARD.rotated(Vector3.RIGHT,0.12).rotated(Vector3.UP,s.zero-0.19)
			if s.key!="bow":target=target.rotated(Vector3.UP,turn)
			g.aim(i,hull*target)
		g.pose(a1)
		models.animate_vehicle(a1,0.8,0.26,1.0,false,false)
		for s in g.stations:
			var label:String=id+" "+s.key
			var socket:=Guns.PATHS[s.key] as String
			var node:=a1.get_node(socket) as MeshInstance3D
			var twin:=copy.get_node(socket) as MeshInstance3D
			check(node.mesh==twin.mesh and node!=twin and node.mesh.get_surface_count()==1,label+" independent cached mesh")
			var frame:=a1.transform
			var tf:=node.transform
			var part:=node.get_parent() as Node3D
			while part!=a1:
				tf=part.transform*tf
				part=part.get_parent()
			frame=frame*tf
			var tip:Vector3=frame*node.get_node("Muzzle").position
			check(tip.distance_to(s.muzzle)<0.0001,label+" articulated muzzle")
			check(frame.origin.distance_to(s.origin)<0.0001,label+" pivot")
			check(-frame.basis.z.dot(s.dir)>0.999999,label+" bore direction")
			check(s.on,label+" trained")
			if s.key=="coax":
				var gun:=a1.get_node("Turret/Gun") as Node3D
				check(absf(node.rotation.x-gun.rotation.x)<0.0001,label+" follows cannon elevation")
	if "roof" in Guns.ROSTER[id] or (spec.us and not spec.has("arc")):
		check(a0.find_children("AAMount","Node3D",true,false).size()==1,id+" only one pintle")
		var pintle:=a0.get_node("Turret/AAMount") as Node3D
		pintle.rotation.y=0.76
		g.pose(a0,true)
		check(is_equal_approx(pintle.rotation.y,0.76),id+" legacy AI retains turret control")
	a0.free()
	a1.free()
	copy.free()

func belts(id:String,g,a):
	g.refill()
	for i in g.stations.size():
		var s:Dictionary=g.stations[i]
		var label:String=id+" "+s.key
		var dir:Vector3=Vector3.BACK if s.key=="rear" else Vector3.FORWARD
		g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
		var fired:int=s.shots
		var ok:=true
		while s.ammo>0:
			if not g.fire(i):
				ok=false
				break
			if g.fire(i):ok=false
			if s.belt==0 and s.ammo>0:
				if s.reload<=0:ok=false
				g.step(s.cycle-0.05,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
				if g.fire(i) or s.belt>0:ok=false
				g.step(0.08,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
				if s.belt!=mini(s.size,s.ammo):ok=false
			else:
				g.step(s.gap+0.001,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
		check(ok and s.shots==fired+s.capacity,label+" belt delay, cooldown and final short belt")
		check(s.belt==0 and s.ammo==0 and s.reload==0 and not g.fire(i),label+" empty lockout")
		for j in g.stations.size():
			if j>i:check(g.stations[j].ammo==g.stations[j].capacity,label+" separate reserves")
	g.refill()
	for s in g.stations:
		check(s.shots>=s.capacity and s.ammo==s.capacity and s.belt==s.size,id+" refill, monotonic shot sequence")

func cases(id:String,g,a):
	a.parts.breech=0.0
	g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,Vector3.FORWARD)
	for i in g.stations.size():
		check(g.fire(i)==(g.stations[i].key!="rear"),id+" independent of breech and one another, no rear fire forward")
	for i in g.stations.size():
		var s:Dictionary=g.stations[i]
		var label:String=id+" "+s.key
		var dir:Vector3=Vector3.BACK if s.key=="rear" else Vector3.FORWARD
		a.crew[s.operator]=0
		g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
		check(not s.ready and not g.fire(i),label+" requires assigned crew")
		a.crew[s.operator]=1
		g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
		check(s.ready and g.fire(i),label+" recovered")
		if s.key!="coax":
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,Vector3.UP)
			check(not s.on and not g.fire(i) and s.pitch<=s.arc.z+0.00001,label+" upper stop")
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir)
			var target:=dir.rotated(Vector3.UP,0.25)
			g.step(0.01,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,target)
			check(not s.on and not g.fire(i),label+" slewing")
			g.step(0.5,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,target)
			check(g.fire(i),label+" on target")
		if s.key=="bow" or s.key=="rear":
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,Vector3.LEFT)
			check(not s.on and not g.fire(i),label+" traverse stop")
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,dir.rotated(Vector3.UP,deg_to_rad(75)))
			check(not s.on and absf(wrapf(s.yaw-s.zero,-PI,PI)-s.arc.x)<0.0001,label+" follows to side stop")
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,-dir+Vector3.UP*0.1)
			check(not s.on and s.dir.dot(dir)>0.99999,label+" centres on opposite hemisphere")
		if s.key=="roof":
			var tube:Vector3=Guns.gun_axis(id) if Armor.traverse(id)<PI else g.stations[0].mount
			tube.x=0
			if Armor.traverse(id)==PI:tube.y-=0.033
			var point:=tube+Vector3.FORWARD.rotated(Vector3.RIGHT,0.42)*2.16
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.42,point-s.mount)
			check(not s.on and not g.fire(i),label+" blocks raised cannon")
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,point-s.mount)
			check(s.on and g.fire(i),label+" unmasked when cannon lowers")
		if s.key=="rear" and id!="is2":
			g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,Vector3.BACK.rotated(Vector3.RIGHT,0.19))
			check(not s.on and not g.fire(i),label+" masks engine deck")
	a.dead=true
	g.step(3.0,a,Vector3.ZERO,Basis.IDENTITY,0.0,0.0,Vector3.FORWARD)
	for i in g.stations.size():check(not g.stations[i].ready and not g.fire(i),id+" wreck")
