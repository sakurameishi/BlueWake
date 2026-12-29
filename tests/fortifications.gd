extends SceneTree
# Run with Godot --headless --audio-driver Dummy --script <path to this script>.
const Fort=preload("res://fortifications.gd")
const DT:=1.0/60
class Land:
	var blasted:=false
	func height_at(p:Vector3)->float:
		return 1.0-(2.0*(1.0-smoothstep(0.0,9.0,Vector2(p.x,p.z).length())) if blasted else 0.0)

var failures:=0
var checks:=0
func check(cond:bool,msg:String):
	checks+=1
	if not cond:
		failures+=1
		printerr("FAIL ",msg)

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("_test")

func _test():
	var f:=Fort.new()
	root.add_child(f)
	var land:=Land.new()
	f.setup(null,land)
	for kind in ["bunker","hangar","house","wall","fuel","tree","sandbags","stores","obstacle"]:
		var site:=f.place(kind,Vector3((f.sites.size()+1)*100,0,0),0.37)
		var frame:Transform3D=site.frame
		var c:Vector3=frame*Vector3(0,0,-2.61 if kind=="fuel" else 0)
		var a:=c+Vector3.UP*24
		var b:=c-Vector3.UP*0.1
		var hit:=f.trace(a,b,0.01)
		check(not hit.is_empty() and hit[1].id==site.id,kind+" hit")
		if kind=="bunker":
			check(f.trace(frame*Vector3(2.5,1.75,-7),frame*Vector3(2.5,1.75,-1)).is_empty(),"embrasure")
			check(not f.trace(frame*Vector3(2.5,0.85,-7),frame*Vector3(2.5,0.85,-1)).is_empty(),"breastwork")
		if kind=="hangar":
			check(f.trace(frame*Vector3(0,2,-14),frame*Vector3(0,2,0)).is_empty(),"open hangar door")
		if not hit.is_empty():
			f.blast(hit[0],1.4,0.17,hit)
			check(not site.dead,kind+" survives single gun round")
		check(f.blast(c,24,2.8)>0 and site.dead,kind+" centre bomb")
		check(f.trace(a,b).is_empty(),kind+" cleared cover")
		check(f.blast(c,24,2.8)==0,kind+" no repeated destruction")
		f.step(DT)
		check(site.node.mesh!=null,kind+" persistent wreck")
		check(f._debris.size()<=24,"debris cap")
	check(f.secondary.size()==3,"each fuel tank detonates once")

	var hangar:=f.place("hangar",Vector3(0,0,160),1.2)
	check(f.blast(hangar.frame*Vector3(15,9,11),24,2.8)>0 and not hangar.dead,"partial roof collapse")
	for kind in ["sandbags","wall"]:
		var site:=f.place(kind,Vector3.ZERO if kind=="wall" else Vector3(0,0,-80),0.52)
		var frame:Transform3D=site.frame
		var a:Vector3=frame*Vector3(0,0.61,-6)
		var b:Vector3=frame*Vector3(0,0.61,6)
		var hit:=f.trace(a,b)
		check(not hit.is_empty(),kind+" initial cover")
		if hit.is_empty(): continue
		var n:=f.blast(hit[0],10,1.0,hit)
		check(n>0 and n<site.parts.size(),kind+" local breach")
		check(f.trace(a,b).is_empty(),kind+" open line of sight")
		var side:=frame.basis.x*3.1
		check(not f.trace(a+side,b+side).is_empty(),kind+" flank cover")
		land.blasted=kind=="wall"
		f.step(DT)
		if kind=="wall":
			check(site.node.mesh.get_aabb().position.y< -1.2,"wreck follows crater")
	for i in 200: f.step(DT)
	check(f._debris.is_empty(),"debris settled")
	print("FORTIFICATIONS ",checks-failures,"/",checks)
	f.queue_free()
	await process_frame
	quit(int(failures>0))
