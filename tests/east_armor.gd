extends SceneTree

const Armor=preload("res://armor.gd")
const Models=preload("res://ground_models.gd")
const Guns=preload("res://tank_guns.gd")
const WHEELS={"t3485":5,"is2":6,"isu152":6,"pz4":8,"panther":8,"stug3":6}
var checks:=0
var failures:=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		print("FAIL ",label)
		failures+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	var models:=Models.new()
	for side in 2:
		var pacific=models.build("rifle",side==0)
		models.east=true
		var europe=models.build("rifle",side==0)
		var europe_mg=models.build("rifle",side==0,true)
		check(pacific.get_node("Body").mesh!=europe.get_node("Body").mesh,"distinct uniform cache")
		check(europe_mg.has_node("AAMount/MachineGun/Muzzle"),"support weapon socket")
		models.east=false
		var again=models.build("rifle",side==0)
		check(pacific.get_node("Body").mesh==again.get_node("Body").mesh,"Pacific cache unchanged")
		for soldier in [pacific,europe,europe_mg,again]:soldier.free()
		for id:String in Armor.EAST_ROSTERS[side]:
			check(id not in Armor.ROSTERS[side] and Armor.TYPES[id].us==(side==0),id+" roster isolation")
			sample(models,id)
	check(Armor.ROSTERS==[["sherman","pershing","m16"],["chi_ha","ha_go","tk94","ta_se"]],"unchanged network slots")
	print("EAST ARMOR ",checks-failures," / ",checks)
	quit(int(failures>0))

func sample(models,id:String):
	var spec:Dictionary=Armor.TYPES[id]
	var a:=Armor.new(id)
	var model:Node3D=models.build("tank",spec.us,false,id)
	var turret:=model.get_node("Turret") as MeshInstance3D
	var gun:=turret.get_node("Gun") as MeshInstance3D
	var muzzle:=gun.get_node("Muzzle") as Node3D
	check(gun.position.is_equal_approx(Guns.gun_axis(id)),id+" barrel swivel")
	check(turret.position.is_equal_approx(Armor.pivot(id)),id+" shared pivot")
	check(model.get_node("WheelsL").multimesh.instance_count==WHEELS[id],id+" road wheels")
	check(muzzle.position.z<0 and absf(muzzle.position.z+spec.tube)<0.001,id+" tube length")
	check((turret.position+gun.position+muzzle.position).z< -spec.size.z*0.5,id+" overhang")
	for path in ["Body","Turret","Turret/Gun","SuspensionL","WheelsL","TrackR"]:
		var node:=model.get_node(path)
		var box:AABB=node.multimesh.mesh.get_aabb() if node is MultiMeshInstance3D else node.get_aabb()
		check(box.is_finite() and box.has_volume(),id+" geometry "+path)
	var pose:=gun.position
	models.animate_vehicle(model,2.73,5.66,1.0,true,false)
	check(gun.position.z>pose.z and model.get_node("BrokenL").visible and model.get_node("TrackR").visible,id+" separate damage and recoil")
	models.animate_vehicle(model,2.73,5.66,0.0,false,false)
	check(gun.position.is_equal_approx(pose) and model.get_node("TrackL").visible,id+" recoil recovery")
	var ammo:=Armor.loadout(id)
	check(ammo.ap+ammo.he==spec.ammo,id+" ammo split")
	var lateral:=Vector3(spec.size.x,0.69*spec.turret_y,0)
	var p=a.contact(lateral,Vector3(0,lateral.y,0),0)
	check(p!=null and a.strike(p,Vector3.LEFT,100,"is2","ap").penetrated,id+" side penetration")
	var angle:=Armor.traverse(id)
	if id in ["isu152","stug3"]:
		check(is_equal_approx(rad_to_deg(angle),5.0 if id=="isu152" else 10.0),id+" traverse")
		var nose:=Vector3(0,spec.turret_y+gun.position.y,-8)
		var face=a.contact(nose,nose+Vector3.BACK*10,0,-angle)
		check(face!=null and face.is_equal_approx(a.contact(nose,nose+Vector3.BACK*10,0,angle)),id+" fixed housing")
		var fresh:=Armor.new(id)
		for item in fresh.layout(angle):
			check(item.yaw==(angle if item.key=="breech" else 0.0),id+" module "+item.key)
		var shell:=fresh.strike(face,Vector3.BACK,100,"is2","ap",angle)
		check(shell.face=="战斗室正面" and fresh.parts.breech<=0,id+" disabled breech")
	else:check(is_equal_approx(angle,PI),id+" full rotation")
	model.free()
