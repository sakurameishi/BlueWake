extends SceneTree
const Frame = preload("res://airframes.gd")
const Flight = preload("res://flight.gd")
var checks := 0
var failed := 0
var label := ""
var used := {}

func _initialize():
	if DisplayServer.get_name() != "headless" or AudioServer.get_driver_name() != "Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool, reason:String):
	checks += 1
	if not ok:
		print("FAIL ",label," ",reason)
		failed += 1

func create(jp:bool, model:int, kind:="player") -> Frame:
	var craft := Frame.new()
	root.add_child(craft)
	craft.build(kind,jp,model)
	return craft

func visible_count(parts:Array) -> int:
	var n := 0
	for node in parts:
		if node.visible: n += 1
	return n

func check_controls(craft:Frame):
	craft.pose(0,0,1,1,1,0,0,{}, {})
	var wheel := craft._wheels[0].position
	var hook := craft._hook.basis
	check(craft._props[0].visible and not craft._discs[0].visible,"parked propeller")
	check(craft._brakes.size() == (2 if craft.variant == 1 else 0),"split leaf count")
	for brake in craft._brakes:
		check(brake.basis.is_equal_approx(Basis.IDENTITY),"landing brake interlock")
	craft.pose(0.1,1,0,0,1,1,1,{}, {})
	craft.set_rudder(0.24)
	check(craft._discs[0].visible and not craft._props[0].visible,"running propeller")
	check(wheel.distance_to(craft._wheels[0].position)>0.5,"gear travel")
	check(not hook.is_equal_approx(craft._hook.basis),"hook travel")
	for side in 2:
		check(craft._ailerons[side].basis.z.y * (-1 if side == 0 else 1) > 0.1,"roll direction")
		check(craft._elevators[side].basis.z.y > 0.1,"pitch direction")
		check(craft._flaps[side].basis.z.y < -0.1,"flap direction")
		if craft.variant == 1:
			check(craft._brakes[side].basis.z.y > 0.2,"upper brake direction")
	var rudder := craft._rudder.basis
	craft.pose(0.2,1,0,0,1,0,0,{}, {"left":0.0,"tail":0.0,"engine":0.2})
	craft.set_rudder(-0.24)
	check(not rudder.is_equal_approx(Basis.IDENTITY) and craft._rudder.basis.is_equal_approx(rudder),"jammed rudder")
	check(craft._damage.left.visible and not craft._damage.right.visible and craft._damage.engine.visible,"local scars")

func check_loadout(craft:Frame):
	for land in [false,true]:
		for slot in 3:
			var stores := Flight.stores(craft.variant,slot,land)
			craft.pose(1,0.5,0,0,0,0,0,stores,{})
			for key in craft._cargo:
				check(visible_count(craft._cargo[key])==stores[key],"visible %s slot %d" % [key,slot])
			for n in range(stores.bomb,0,-1):
				var bomb: Node3D = craft._cargo.bomb[-n]
				check(bomb.visible and bomb.position.is_equal_approx(Flight.bomb_port(n)),"release point %d" % n)
				stores.bomb -= 1
				craft.pose(2,0.5,0,0,0,0,0,stores,{})
				check(not bomb.visible and visible_count(craft._cargo.bomb)==n-1,"released bomb %d" % n)
	check(not craft._damage.left.visible,"restored airframe")

func run():
	for jp in [false,true]:
		var span := 0.0
		for model in 3:
			label = ("JP" if jp else "US")+str(model)
			var craft := create(jp,model)
			check(craft.variant == model and craft.japanese == jp,"airframe selection")
			var mesh: Mesh = craft.get_node("airframe").mesh
			check(not used.has(mesh),"unique geometry")
			used[mesh] = true
			check(mesh.get_aabb().size.x > span+0.8,"increasing span")
			span = mesh.get_aabb().size.x
			var points: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for s in [-1,1]:
				for gun in 3:
					check(points.has(craft.gun_port(s,gun)),"flash on visible muzzle %d" % gun)
			check_controls(craft)
			check_loadout(craft)
			var second := create(jp,model)
			check(second.get_node("airframe").mesh == mesh,"reused mesh")
			check(second.get_child_count() == craft.get_child_count(),"cached attachments")
			check(second._ailerons[0].basis.is_equal_approx(Basis.IDENTITY),"independent animation")
			craft.stabilize_player_shading()
			check(second.get_node("airframe").material_override == null,"independent paint")
			print(label,"  span ",snappedf(span,0.01)," m  vertices ",points.size(),"  parts ",craft.get_child_count())
			second.free()
			craft.free()
		label = "legacy AI"
		var ai := create(jp,1,"bomber")
		ai.pose(0,1,0,0,0,0,0,{}, {})
		check(ai.variant==0 and ai._props.size()==2 and ai._wheels.is_empty(),"original twin")
		ai.free()
	print("AIRCRAFT MODELS ",checks-failed," / ",checks)
	quit(1 if failed else 0)
