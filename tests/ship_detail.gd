extends SceneTree
# Confirm that cached port/starboard views, gun animation and damage use
# the same geometry that the rendering server receives.
const Model=preload("res://ships.gd")
const AIM=Vector3(2500,0,-580)
var tests:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(pass_:bool, label:String):
	tests+=1
	if not pass_: failures+=1
	print("PASS " if pass_ else "FAIL ",label)

func mount_geometry(row:Array,count:int)->bool:
	var v:PackedVector3Array=row[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var muzzle:Vector3=row[4]
	var s:=absf(muzzle.z)/21.95
	# A complete ring at the crown and a separate return surface inside
	# each bore, symmetrically placed around the salvo origin.
	var axis:=Vector3(0,2.51,signf(muzzle.z)*16.61).normalized()
	for i in count:
		var tip:=muzzle+Vector3.RIGHT*(i-(count-1)*0.5)*2.93*s
		var lip:=0
		var bore:=0
		for point in v:
			var delta:Vector3=(point-tip)/s
			if delta.length_squared()>0.7: continue
			var depth:float=-delta.dot(axis)
			var radius:float=(delta+axis*depth).length()
			if absf(depth)<0.004 and absf(radius-0.345)<0.004: lip+=1
			if depth>0.54 and absf(radius-0.205)<0.004: bore+=1
		if lip<24 or bore<24: return false
	return true

func run():
	for kind in Model.DIM:
		var silhouettes:=[]
		for us in [true,false]:
			var one:=Model.new()
			var other:=Model.new()
			root.add_child(one)
			root.add_child(other)
			one.build(kind,us)
			other.build(kind,us)
			var tag:String=kind+(" US " if us else " JP ")
			var mounts:=[]
			var radar:MeshInstance3D
			var bridge:MeshInstance3D
			var good:=true
			var triangles:=0
			for mesh in one.get_children():
				var shape:AABB=mesh.get_aabb()
				good=good and shape.position.is_finite() and shape.size.is_finite()
				triangles+=int(mesh.mesh.surface_get_array_index_len(0)/3.0)
			for row in one._moving:
				if row[2]=="radar": radar=row[0]
				if row[2]=="bridge": bridge=row[0]
				if row[4]!=Vector3.ZERO: mounts.append(row)
			print(tag,triangles," total triangles including hidden components")
			check(good and triangles>18000 and one.get_child_count()<28,tag+"bounded batched geometry")
			check(bridge!=null and radar!=null and bridge.mesh.surface_get_array_index_len(0)>6000,tag+"separate bridge and radar")
			silhouettes.append(bridge.get_aabb())
			if kind=="carrier":
				var world: AABB=bridge.transform*bridge.get_aabb()
				check(world.position.x>9.9,tag+"island clear of landing path")
			var expected:int={"destroyer":3,"cruiser":4,"battleship":3,"carrier":0}[kind]
			var origins:=one.salvo_origins(AIM)
			check(mounts.size()==expected and origins.size()==expected,tag+"mount and broadside counts")
			for i in mounts.size():
				var row:Array=mounts[i]
				var node:MeshInstance3D=row[0]
				var m:Vector3=row[4]
				var line:Vector3=origins[i]-node.position
				var goal:Vector3=AIM-node.position
				var facing:=Vector2(line.x,line.z).normalized().dot(Vector2(goal.x,goal.z).normalized())
				check(mount_geometry(row,3 if kind=="battleship" else 2) and facing>0.999 and
					origins[i].distance_to(node.transform*m)<0.005,tag+"bore alignment "+str(i))
			one.pose(1.0,{"guns":0,"bridge":0},AIM)
			check(not radar.visible and bridge.scale.y<0.7 and one.salvo_origins(AIM).is_empty() and
				other.salvo_origins(AIM).size()==expected and other.get_node("Bridge").material_override==null and
				other.get_node("Bridge").mesh==bridge.mesh,tag+"shared mesh, independent damage")
			one.pose(1.0,{},AIM)
			check(radar.visible and bridge.scale==Vector3.ONE and one.salvo_origins(AIM).size()==expected,tag+"restored geometry")
			one.free()
			other.free()
		check(silhouettes[0]!=silhouettes[1],kind+" distinct bridge silhouettes")
	print("MODELS ",tests-failures," / ",tests)
	quit(0 if failures==0 else 1)
