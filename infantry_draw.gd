extends Node3D
## One draw per uniform and articulated part, independent of platoon size.
## Sockets stay on each man's own transform for aiming, hits and animation.
## The passengers still parented to landing craft use their own local meshes.
class Soldier:
	var root:Node3D
	var left:Node3D
	var right:Node3D
	var torso:Node3D
	var gun:Node3D
	func _init(actor:Node3D):
		root=actor
		left=actor.get_node("LegL")
		right=actor.get_node("LegR")
		torso=actor.get_node_or_null("AAMount")
		if torso!=null:gun=torso.get_node("MachineGun")

var _members:Array[Soldier]=[]
var _parts:Array[MultiMesh]=[]
var _left:MultiMesh
var _right:MultiMesh
var _body:MultiMesh
var _gun:MultiMesh
var _distant:MultiMesh
var _capacity:=0
var detail_range:=375.0

func configure(entries:Array):
	for entry in entries:
		if entry[3]==null:continue
		var node:=MultiMeshInstance3D.new()
		var batch:=MultiMesh.new()
		batch.transform_format=MultiMesh.TRANSFORM_3D
		batch.mesh=entry[3]
		node.multimesh=batch
		node.name=entry[0]
		add_child(node)
		match entry[0]:
			"LegL":_left=batch
			"LegR":_right=batch
			"Body","AAMount":_body=batch
			"MachineGun":_gun=batch
			"Distant":
				node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_distant=batch
				continue
		_parts.append(batch)

func register(actor:Node3D):
	_members.append(Soldier.new(actor))

func _process(_delta:float):
	var camera:=get_viewport().get_camera_3d()
	if camera!=null:draw_people(to_local(camera.global_position))

func draw_people(eye:Vector3):
	# Rebuild the dense prefix only. Keep the buffers across losses and waves.
	if _capacity<_members.size():
		_capacity=maxi(32,_capacity)
		while _capacity<_members.size():_capacity*=2
		for batch in _parts:batch.instance_count=_capacity
		_distant.instance_count=_capacity
	var near_count:=0
	var far_count:=0
	var kept:=0
	for soldier in _members:
		var actor:=soldier.root
		if not is_instance_valid(actor) or actor.is_queued_for_deletion():continue
		_members[kept]=soldier
		kept+=1
		var frame:=actor.transform
		var dist:=frame.origin.distance_squared_to(eye)
		if dist>1180.0*1180.0 or not actor.visible:continue
		if dist>detail_range*detail_range:
			_distant.set_instance_transform(far_count,frame)
			far_count+=1
			continue
		_left.set_instance_transform(near_count,frame*soldier.left.transform)
		_right.set_instance_transform(near_count,frame*soldier.right.transform)
		if _gun!=null:
			frame*=soldier.torso.transform
			_gun.set_instance_transform(near_count,frame*soldier.gun.transform)
		_body.set_instance_transform(near_count,frame)
		near_count+=1
	_members.resize(kept)
	for batch in _parts:
		if batch.visible_instance_count!=near_count:batch.visible_instance_count=near_count
	if _distant.visible_instance_count!=far_count:_distant.visible_instance_count=far_count
