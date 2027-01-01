extends RefCounted
## One towed gun on a dug-in carriage. Its shield, operators and breech
## have different collision volumes. The trail never pivots with the barrel.
const SHIELD:=AABB(Vector3(-0.97,0.36,-0.39),Vector3(1.94,1.19,0.18))
const CRADLE:=AABB(Vector3(-0.305,0.75,-0.21),Vector3(0.61,0.53,0.96))
const AXLE:=AABB(Vector3(-0.99,0.04,-0.24),Vector3(1.98,0.76,0.48))
const BODY:=AABB(Vector3(-0.23,0.16,-0.22),Vector3(0.46,1.21,0.43))
var operators:=[true,true]
var shield:=1.0
var breech:=1.0
var fired:=0

func valid_target(u,at:Vector3)->bool:
	var local:Vector3=u.model.basis.transposed()*(at-u.aim_point())
	var elevation:=atan2(local.y,Vector2(local.x,local.z).length())
	return local.z < -6.0 and absf(atan2(-local.x,-local.z))<=u.spec.arc and elevation>=-0.087 and elevation<=0.38

func crew_center(u,i:int)->Vector3:
	return u.mount.get_node("Gunner" if i==0 else "Loader").position

func exposed(u)->Vector3:
	return (u.model.transform*u.mount.transform)*(crew_center(u,0 if operators[0] else 1)+Vector3.UP)

func reload_factor()->float:
	return 1.0 if operators[0] and operators[1] else 1.72

func contact(u,a:Vector3,b:Vector3,pad:float)->Variant:
	# The battle passes points in carriage space and expects one local hit.
	if not AABB(Vector3(-2,0,-4),Vector3(4,1.8,6)).grow(pad).intersects_segment(a,b) is Vector3:
		return null
	var best=AXLE.grow(pad).intersects_segment(a,b)
	var inv:Transform3D=u.mount.transform.affine_inverse()
	var start:=inv*a
	var end:=inv*b
	var shapes:=[CRADLE]
	if shield>0:shapes.append(SHIELD)
	for i in 2:
		if operators[i]:
			var body:=BODY
			body.position+=crew_center(u,i)
			shapes.append(body)
	for shape:AABB in shapes:
		var h=shape.grow(pad).intersects_segment(start,end)
		if h==null:continue
		var point:Vector3=u.mount.transform*h
		if best==null or a.distance_squared_to(point)<a.distance_squared_to(best):best=point
	var tube:=AABB(Vector3(-0.089,-0.1,u.muzzle.position.z),Vector3(0.178,0.2,-u.muzzle.position.z+0.8))
	var g:Transform3D=u.gun.transform.affine_inverse()
	var h=tube.grow(pad).intersects_segment(g*start,g*end)
	if h!=null:
		var point:Vector3=u.mount.transform*(u.gun.transform*h)
		if best==null or a.distance_squared_to(point)<a.distance_squared_to(best):best=point
	return best

func _lose(u,index:int):
	if not operators[index]:return
	operators[index]=false
	u.mount.get_node("Gunner" if index==0 else "Loader").visible=false
	u.reload=maxf(3.7,u.reload*1.35)

func damage(u,p:Vector3,amount:float,direct:bool,single:bool,mm:float)->String:
	var local:Vector3=(u.model.transform*u.mount.transform).affine_inverse()*p
	var plate:bool=shield>0 and SHIELD.grow(0.055).has_point(local)
	var note:="压制炮位"
	if direct and single:
		var man:=-1
		for i in 2:
			if operators[i] and BODY.grow(0.06).has_point(local-crew_center(u,i)):man=i
		if man>=0:
			_lose(u,man)
			note="炮手失能" if man==0 else "装填手失能"
		elif plate and mm<12:
			return "炮盾挡下射击"
		elif plate:
			shield-=amount*2.3
			note="炮盾受损"
			if mm>=37:breech-=amount*1.2
		elif mm>=12:
			breech-=amount*2.6
			note="炮架受损"
	else:
		# A near miss behind the position can reach both men, even while
		# the shield still protects them from fragmentation from the front.
		var factor:=0.31 if shield>0 and local.z < -0.12 else 1.0
		for i in 2:
			if not operators[i]:continue
			var r:=local.distance_to(crew_center(u,i)+Vector3.UP*0.86)
			if amount*factor>0.14+0.023*r:
				_lose(u,i)
				note="炮组受创"
		if shield>0:shield-=amount*(1.9 if direct else 0.74)
		breech-=amount*(1.51 if direct else 0.69)
	if shield<=0 and u.mount.get_node("Shield").visible:
		u.mount.get_node("Shield").visible=false
		note="炮盾摧毁"
	u.suppressed=maxf(u.suppressed,clampf(amount*6.0,0.32,4.0))
	if breech<=0 or not operators.has(true):
		u.turret=0.0
		return "炮架摧毁" if breech<=0 else "炮组失能"
	return note
