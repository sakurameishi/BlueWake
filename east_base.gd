extends RefCounted
## Composite rear airstrips outside the historical ground sectors. The
## shorter east-west approach is intentional. It changes no street distances.
const NAMES:=[["雅克-9","伊尔-2"],["Bf 109 G","Fw 190 F-8"]]
const FIELD=preload("res://island_airfield.gd")
const X:=3220.0
const HALF:=538.0
const LEVEL:=32.0

static func center(code:String,side:int)->Vector3:
	if code=="berlin":
		return Vector3(-405,LEVEL,-3220) if side==0 else Vector3(-2850,LEVEL,410)
	return Vector3(X,LEVEL,-680) if side==0 else Vector3(-2830,LEVEL,215)

static func direction(code:String,side:int)->float:
	if side==1:return PI*0.5
	return PI if code=="berlin" else -PI*0.5

static func field(game,side:int):
	var code:String=game.land.code
	var h:=direction(code,side)
	var pads:Array[Vector2]=[Vector2(-121,-250),Vector2(-121,-167),Vector2(-121,-84),Vector2(108,315)]
	return FIELD.new(game,{"index":0 if side==0 else 8,"center":center(code,side),"heading":h,
		"half_length":HALF,"half_width":33.0,"hangars":pads,"base_label":"苏军野战机场" if side==0 else "德军野战机场"})

static func stores(de:bool,design:int,slot:int)->Dictionary:
	var stock:={"gun":(300 if de else 240) if design==0 else (500 if de else 360),"bomb":0,"rocket":0,"torpedo":0}
	if design==1:
		stock.bomb=[2,4,0][slot]
		if not de and slot!=1:stock.rocket=4
	return stock

static func equipment(de:bool,design:int,slot:int)->String:
	if design==0:return "制空截击"
	return ["轻载轰炸" if de else "混合支援","密集轰炸","轻装扫射" if de else "火箭支援"][slot]

static func build(land,side:int):
	var base=land.g.fields[side]
	# Hangars, huts and the fuel point have physical, damageable sections.
	for p in base.hangars:
		land.forts.place("hangar",base.world(Vector3(p.x,0,p.y)),-base.heading+signf(p.x)*PI/2)
	for item in [["tower",-106,37],["post",-118,90],["stores",117,-96],["shed",116,-144],["fuel",128,-226],["sandbags",95,355],["shed",-131,303]]:
		land.forts.place(item[0],base.world(Vector3(item[1],0,item[2])),-base.heading+signf(item[1])*PI/2)
	# Wooden threshold boards on both edges make the landing run legible
	# from the cockpit. A single draw batch per field.
	var mesh:=MultiMesh.new()
	mesh.transform_format=MultiMesh.TRANSFORM_3D
	mesh.use_colors=true
	mesh.mesh=BoxMesh.new()
	mesh.instance_count=2*17+2*2*9
	var n:=0
	for sign_x in [-1,1]:
		for j in range(-8,9):
			mesh.set_instance_transform(n,Transform3D(base.basis.scaled_local(Vector3(0.4,0.62,1.8)),base.world(Vector3(40*sign_x,0.31,j*60))))
			mesh.set_instance_color(n,Color("efe7cb"))
			n+=1
		for sign_z in [-1,1]:
			for j in 9:
				mesh.set_instance_transform(n,Transform3D(base.basis.scaled_local(Vector3(0.55,0.42,0.55)),base.world(Vector3(39*sign_x,(j+0.5)*0.42,sign_z*514))))
				mesh.set_instance_color(n,Color("aa4332" if j%2==0 else "ede0be"))
				n+=1
	var marker:=MultiMeshInstance3D.new()
	marker.multimesh=mesh
	var paint:=StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo=true
	paint.vertex_color_is_srgb=true
	marker.material_override=paint
	land.add_child(marker)

