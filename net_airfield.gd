extends Node3D
# Airfield local space matches Flight.runway. Each team starts facing -Z.
# Static geometry is cached by nation. The four twin mounts remain articulated.
const Models=preload("res://ground_models.gd")
const POSTS:=[Vector3(-90,16,-180),Vector3(90,16,-180),Vector3(-90,16,180),Vector3(90,16,180)]
static var _compiled:={}
var batteries:Array[Node3D]=[]

func build(jp:bool):
	if not batteries.is_empty(): return
	var kit:=Models.new()
	for p:Vector3 in POSTS:
		var gun:=kit.build("aa",not jp)
		gun.position=p
		add_child(gun)
		batteries.append(gun)
		point_battery(p,Vector3(p.x,124,p.z))
	if not _compiled.has(jp):
		var yard:=Works.new()
		_compiled[jp]=yard.compile(jp)
	var meshes:Array=_compiled[jp]
	for i in meshes.size():
		var node:=MeshInstance3D.new()
		node.name=["Coral strip","Operations","Tree belt"][i]
		node.mesh=meshes[i]
		if i==0: node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

func point_battery(origin:Vector3,velocity:Vector3):
	for i in batteries.size():
		if origin.distance_squared_to(POSTS[i])>225.0: continue
		var mount:=batteries[i].get_node("Turret") as Node3D
		mount.rotation.y=atan2(-velocity.x,-velocity.z)
		mount.get_node("Gun").rotation.x=clampf(atan2(velocity.y,Vector2(velocity.x,velocity.z).length()),0.07,1.45)
		return

# Draw paint, seams and rubber on the same triangles as the paving, so
# there are no overlapping decal planes or distant flashing stripes.
const PAVING:="""
shader_type spatial;
varying vec3 here;
void vertex(){ here=VERTEX; }
float hash2(vec2 p){
	vec3 a=fract(vec3(p.xyx)*vec3(0.1031,0.11369,0.13787));
	a+=dot(a,a.yzx+19.19);
	return fract((a.x+a.y)*a.z);
}
float noise2(vec2 p){
	vec2 i=floor(p), u=fract(p);
	u=u*u*(3.0-2.0*u);
	return mix(mix(hash2(i),hash2(i+vec2(1,0)),u.x),
		mix(hash2(i+vec2(0,1)),hash2(i+vec2(1)),u.x),u.y);
}
float stroke(float d,float soft){return 1.0-smoothstep(-soft,soft,d);}
float digit(vec2 p,int n){
	vec2 a=abs(p);
	float h=max(a.x-4.8,min(a.y,abs(a.y-10.0))-1.15);
	float post=n==8 ? a.x : p.x;
	if(n==6){ post=p.y>0.0 ? a.x : -p.x; }
	float v=max(abs(post-4.1)-1.12,a.y-10.9);
	return n==1 ? v : min(h,v);
}
void fragment(){
	vec2 p=here.xz;
	vec2 a=abs(p);
	float aa=max(0.018,length(fwidth(p))*0.37);
	float gr=noise2(p*0.058);
	float grain=mix(noise2(p*1.41),0.5,smoothstep(0.20,1.65,aa));
	float broad=noise2(p*0.013);
	vec3 ground=mix(vec3(0.25,0.33,0.17),vec3(0.54,0.50,0.28),0.7*broad+0.3*gr);
	vec3 beach=mix(vec3(0.55,0.465,0.31),vec3(0.86,0.82,0.65),gr);
	float edge=max(a.x-220.0,a.y-730.0);
	ground=mix(ground,beach,smoothstep(-16.0,12.0,edge+gr*18.0));
	ground*=0.69+0.31*smoothstep(-1.0,5.0,here.y);
	float strip=max(a.x-36.0,a.y-630.0);
	float apron=max(abs(a.x-141.0)-46.0,a.y-454.0);
	float taxi=max(a.x-135.0,min(abs(a.y-395.0),a.y)-10.5);
	float field=min(strip,min(apron,taxi));
	float slab=hash2(floor(p/vec2(8.0,10.0)));
	vec2 grid=abs(mod(p,vec2(8.0,10.0))-vec2(4.0,5.0));
	float seam=stroke(min(4.0-grid.x,5.0-grid.y)-0.043,aa);
	float rubber=stroke(abs(a.x-1.75-gr*0.4)-0.72,aa+0.37);
	rubber*=smoothstep(235.0,425.0,a.y)*(1.0-smoothstep(500.0,565.0,a.y));
	vec3 base=vec3(0.327,0.329,0.302)*(1.0+0.09*slab-0.18*seam-0.27*rubber);
	ground=mix(ground,vec3(0.56,0.48,0.32),stroke(field-2.8-gr*3.0,aa+2.6));
	ground=mix(ground,base,stroke(field,aa+0.11));
	float guide=max(max(36.0-a.x,a.x-132.0),min(abs(a.y-395.0),a.y)-0.19);
	ground=mix(ground,vec3(0.93,0.72,0.27),stroke(guide,aa));
	float marks=max(abs(a.x-33.8)-0.53,a.y-617.0);
	marks=min(marks,max(max(a.x-0.89,abs(mod(p.y+28.0,56.0)-28.0)-15.0),a.y-512.0));
	marks=min(marks,max(max(abs(mod(a.x,5.4)-2.7)-1.46,abs(a.y-591.0)-20.5),a.x-31.0));
	marks=min(marks,max(abs(a.x-15.0)-3.4,abs(a.y-448.0)-23.0));
	if(a.y>514.0 && a.y<567.0){
		vec2 q=vec2(p.x*sign(p.y),a.y-544.0);
		marks=min(marks,min(digit(q+vec2(7.7,0.0),p.y>0.0?3:1),digit(q-vec2(7.7,0.0),p.y>0.0?6:8)));
	}
	ground=mix(ground,vec3(0.926,0.906,0.792),stroke(marks,aa)*(0.81+0.16*gr));
	ALBEDO=ground*(0.78+0.16*grain+0.26*gr);
	ROUGHNESS=0.93;
}
"""

class Works extends "res://ground_models.gd":
	const FLOOR:=16.0
	const INK:=Color("233038")
	const BONE:=Color("d4c9a9")
	const BEAM:=Color("4e5848")
	const SHADE:=Color("303a34")
	const SAFETY:=Color("e1a349")
	var rng:=RandomNumberGenerator.new()
	var roof:=Color("647367")

	func compile(jp:bool)->Array:
		_us=not jp
		roof=Color("726e53") if jp else Color("5e7065")
		rng.seed=34109 if jp else 51978
		_coast()
		_part("Field")
		var shader:=Shader.new()
		shader.code=PAVING
		var paving:=ShaderMaterial.new()
		paving.shader=shader
		_parts[0][3].surface_set_material(0,paving)
		for side:float in SIDES:
			for z:float in [-319,-228,-62,49,254,338]:
				_hangar(Vector3(156*side,FLOOR,z),-side)
			for z:float in [-180,180]: _battery(Vector3(90*side,FLOOR,z))
			for i in 42:
				var p:=Vector3(38.1*side,FLOOR,-615.0+30*i)
				_box(p+Vector3.UP*0.28,Vector3(0.34,0.56,0.42),SHADE)
				_box(p+Vector3.UP*0.63,Vector3(0.40,0.2,0.48),SAFETY if i%2 else WHITE)
			for z:float in [-485,475]: _windsock(Vector3(63*side,FLOOR,z))
			for z:float in [-130,122]:
				for i in 3:
					var p:=Vector3(side*(138+18*i),FLOOR,z)
					_drum(p,7.2,9,roof.darkened(0.18),16)
					for y:float in [1.0,4.0,8.1]: _drum(p+Vector3.UP*y,7.31,0.17,STEEL,16)
					_drum(p+Vector3.UP*9,7.24,2.1,STEEL,16,1.2)
		_tower(Vector3(-77,FLOOR,327))
		_tower(Vector3(77,FLOOR,-326))
		_part("Buildings")
		for side:float in SIDES:
			for i in 44:
				_palm(Vector3(side*rng.randf_range(190,216),FLOOR,rng.randf_range(-640,640)))
			for i in 28:
				var z:=rng.randf_range(490,693)*(1.0 if i%2 else -1.0)
				_palm(Vector3(side*rng.randf_range(65,185),FLOOR,z))
		_part("Palms")
		return [_parts[0][3],_parts[1][3],_parts[2][3]]

	func _coast():
		# A level airfield with a broken coral rim sloping into the waves.
		var rim:=PackedVector3Array()
		var corners:=[Vector3(-220,FLOOR,730),Vector3(220,FLOOR,730),Vector3(220,FLOOR,-730),Vector3(-220,FLOOR,-730)]
		for i in 4:
			var n:=21 if i%2==0 else 68
			for k in n:
				rim.append(corners[i].lerp(corners[(i+1)%4],float(k)/n))
		_face(corners[0],corners[1],corners[2],corners[3],WHITE)
		for layer in 3:
			var outer:=PackedVector3Array()
			for p in rim:
				var away:=Vector3(p.x/220,0,p.z/730).normalized()
				var q:=p+away*rng.randf_range(11,28)
				q.y=[11.5,2.5,-4.0][layer]+rng.randf_range(-1,1)
				outer.append(q)
			for i in rim.size():
				var j:=(i+1)%rim.size()
				_face(rim[i],outer[i],outer[j],rim[j],WHITE)
			rim=outer

	func _hangar(o:Vector3,side:float):
		var front:=Vector3.RIGHT*side
		var mouth:=o+front*21.0
		_box(o+Vector3.UP*4.55,Vector3(41,9.1,50),roof.darkened(0.13))
		_box(mouth+Vector3.UP*4.36-front*0.52,Vector3(0.24,8.52,42),INK)
		var last:=Vector3(0,9,25.4)
		for i in range(1,13):
			var t:=PI*i/12.0
			var edge:=Vector3(0,9+6.6*sin(t),25.4*cos(t))
			var slope:=(edge-last)
			_box(o+0.5*(last+edge),Vector3(43.6,0.41,slope.length()+0.16),roof,Basis(Vector3.RIGHT,atan2(slope.y,-slope.z)))
			for end:float in SIDES:
				var cap:=o+Vector3.RIGHT*end*20.52
				var a:=cap+Vector3.UP*8.6
				_tri(a,cap+(last if end<0 else edge),cap+(edge if end<0 else last),roof.lightened(0.14))
			last=edge
		for s:float in SIDES:
			_box(mouth+Vector3(0,4.2,s*18.5),Vector3(0.57,8.4,11.3),roof.lightened(0.18))
			_box(mouth+Vector3(0,4.5,s*24.4),Vector3(1.7,9,1.3),SHADE)
			_detail=true
			for i in 5:
				var p:=mouth+Vector3(0,4.25,s*(13.25+2.18*i))+front*0.35
				_box(p,Vector3(0.18,8.43,0.23),BEAM)
				_box(p+Vector3(0,2.1,s),Vector3(0.12,1.4,1.8),GLASS)
			for i in 7:
				var p:=o+Vector3(-17.7+5.9*i,4.25,s*25.2)
				_box(p,Vector3(0.42,8.5,0.5),BEAM)
				_box(p+Vector3(1.92,2.1,0),Vector3(2.94,1.9,0.24),GLASS)
			_detail=false
		_box(mouth+Vector3.UP*8.94,Vector3(1.24,0.72,50.9),BEAM)
		_roundel(o+front*20.65+Vector3.UP*12.23,front,2.55)
		_detail=true
		for k in 6:
			var pile:=mouth+Vector3(side*(4+k%3*2.7),0.93,19+(k/3)*2.1)
			_box(pile,Vector3(2.3,1.85,1.98),WOOD.lightened(0.09*k))
			_box(pile+Vector3.UP*0.54,Vector3(2.4,0.17,2.02),BEAM)
		for k in 7:
			var drum:=mouth+Vector3(side*(4+k%4),0,-20+k/4)
			_drum(drum,0.45,1.35,RED if k%4==0 else BEAM,9)
		_detail=false

	func _roundel(o:Vector3,front:Vector3,r:float):
		if _us:
			_rod(o-front*0.11,o,r,INK,20)
			_mark(o+front*0.025,front,r*0.94)
		else: _mark(o,front,r)

	func _tower(p:Vector3):
		_box(p+Vector3.UP*2.38,Vector3(16,4.76,21),BONE)
		_box(p+Vector3.UP*4.91,Vector3(17,0.46,22),BEAM)
		_box(p+Vector3.UP*9.78,Vector3(8.6,9.8,9.6),roof)
		_box(p+Vector3.UP*14.64,Vector3(15,0.66,16),SHADE)
		_box(p+Vector3.UP*16.02,Vector3(10,2.7,11),BONE)
		_box(p+Vector3.UP*18.61,Vector3(10.3,2.63,11.3),GLASS)
		_box(p+Vector3.UP*20.21,Vector3(12.1,0.6,13),roof)
		_roundel(p+Vector3(0,10.3,4.96),Vector3.BACK,2.94)
		for i in 4:
			var outward:=Vector3.FORWARD.rotated(Vector3.UP,i*PI/2)
			var along:=outward.cross(Vector3.UP)
			var half:=6.0 if i%2 else 5.5
			var rail:=p+outward*(12.68-half)+Vector3.UP*15
			_detail=true
			for k in range(-3,4):
				var post:=rail+along*2.37*k
				_rod(post,post+Vector3.UP*1.14,0.066,STEEL,5)
			_rod(rail-along*7.14+Vector3.UP*1.14,rail+along*7.14+Vector3.UP*1.14,0.07,STEEL,6)
			_detail=false
			for k in range(-3,4):
				_box(p+outward*(11.2-half)+along*(half-0.44)*k/3.0+Vector3.UP*18.6,Vector3(0.24,2.88,0.24),BONE)
			for k in range(-2,3):
				_box(p+outward*(8.07 if i%2 else 10.57)+along*k*3.1+Vector3.UP*2.76,
					Vector3(0.2,1.43,2.1) if i%2 else Vector3(2.1,1.43,0.2),GLASS)
		for i in 6:
			var foot:=p+Vector3(2.8,20.45+i*1.6,-2.8)
			_drum(foot,0.19,1.6,RED if i%2 else BONE,7)
		_drum(p+Vector3(2.8,30.05,-2.8),0.41,0.63,SAFETY,8)
		_box(p+Vector3(-1.75,21.1,1.6),Vector3(3.21,1.72,2.51),BEAM)
		_rod(p+Vector3(-1.75,21.7,1.6),p+Vector3(-1.75,25.3,1.6),0.16,STEEL)
		_box(p+Vector3(-1.75,25.2,1.6),Vector3(6.6,0.48,0.51),BONE,Basis(Vector3.UP,0.42))

	func _windsock(p:Vector3):
		_drum(p,0.16,10.0,STEEL,7)
		var top:=p+Vector3.UP*9.85
		var dir:=Vector3(0.49,-0.23,1.0)
		for i in 5:
			_rod(top+dir*i,top+dir*(i+1),0.81-0.105*i,RED if i%2==0 else BONE,9,0.705-0.105*i)

	func _battery(p:Vector3):
		_drum(p-Vector3.UP*0.15,6.7,0.19,STEEL,24)
		for i in 21:
			var ang:=TAU*i/24
			var facing:=Basis(Vector3.UP,ang)
			var o:=p-facing.z*5.87
			_box(o+Vector3.UP*0.51,Vector3(1.55,1.0,1.29),DUCK,facing)
			_detail=true
			_box(o+Vector3.UP*1.15-facing.x*0.32,Vector3(1.48,0.41,0.98),DUCK.darkened(0.06),facing)
			_detail=false

	func _palm(p:Vector3):
		var scale:=rng.randf_range(0.49,1.2)
		var top:=p+Vector3(rng.randf_range(-1.3,1.3),9.2*scale,rng.randf_range(-1.3,1.3))
		_rod(p,top,0.38*scale,WOOD,5,0.19*scale)
		var phase:=rng.randf_range(0,TAU)
		for i in 8:
			var axis:=Vector3.FORWARD.rotated(Vector3.UP,phase+i*TAU/8)
			var side:=axis.cross(Vector3.UP)*scale*0.69
			var mid:=top+(axis*2.3+Vector3.UP*(0.62+0.9*(i%2)))*scale
			var tip:=top+(axis*4.8+Vector3.UP*rng.randf_range(-2.2,0.54))*scale
			var green:=Color("44572c").lightened(rng.randf_range(0.0,0.19))
			_tri(top,mid+side,mid-side,green)
			_tri(mid-side,mid+side,tip,green.darkened(0.12))
			_detail=true
			_tri(top,mid-side,mid+side,green.darkened(0.28))
			_tri(mid-side,tip,mid+side,green.darkened(0.24))
			_detail=false
