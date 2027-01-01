extends RefCounted
# Intact facades share meshes within a city block. Their hit volumes, floor
# supports and cover belong to each individual address even before a breach.
var f
var facade:=ShaderMaterial.new()
var groups:={}
var rubble:={}
const UP:=Vector3.UP
const SOOT:=Color("393330")
const CLAY:=Color("8f4936")
const ZINC:=Color("48494a")
const GREY:=Color("78756b")
const BRICK:=Color("94583f")
const TIMBER:=Color("584332")
const RUST:=Color("684133")

func _init(forts):
	f=forts
	facade.shader=preload("res://berlin_plaster.gdshader")
	facade.set_shader_parameter("grit",f.terrain._earth.get_shader_parameter("grain"))

static func housing(kind:String)->bool:
	return kind in ["tenement","archway","ruin","factory","masonry","wreck"]

static func model(b,kind:String,v:int):
	match kind:
		"wreck":_truck(b,v)
		"masonry":_court(b,v)
		_:_block(b,kind,v)

static func _court(b,v:int):
	for i in 4:
		var x:=float(i*2-3)
		var h:=2.42 if v!=1 or i!=2 else 0.67
		b._begin("砖砌院墙",0.52)
		b._box(Vector3(x,h*0.5-0.14,0),Vector3(2,h+0.28,0.39),BRICK.darkened(0.04*i))
		b._box(Vector3(x,h,0),Vector3(2,0.16,0.51),GREY,Basis.IDENTITY,false)
		b._box(Vector3(x-0.77,h*0.5,0),Vector3(0.45,h+0.35,0.55),BRICK,Basis.IDENTITY,false)
		b._box(Vector3(x-0.77,h+0.17,0),Vector3(0.55,0.18,0.66),GREY,Basis.IDENTITY,false)

static func _truck(b,v:int):
	var body:Color=[SOOT,RUST,Color("5e5d4b")][v]
	b._begin("车架",0.54)
	b._box(Vector3(0,0.71,0),Vector3(5.5,0.35,1.95),SOOT)
	for x in [-1.71,1.68]:
		for s:float in [-1.0,1.0]:
			var hub:=Vector3(x,0.46,0.94*s)
			b._rod(hub-Vector3.BACK*0.14,hub+Vector3.BACK*0.14,0.48,Color("23201f"),11)
			b._rod(hub-Vector3.BACK*0.17,hub+Vector3.BACK*0.17,0.29,RUST,8,false)
	b._box(Vector3(0,0.44,0),Vector3(4.84,0.19,1.3),SOOT)
	b._begin("发动机和驾驶室",0.52)
	b._box(Vector3(2.07,1.15,0),Vector3(1.34,0.81,1.42),body)
	b._box(Vector3(0.95,1.19,0),Vector3(1.16,0.8,2),body)
	b._box(Vector3(0.94,2.31,0),Vector3(1.37,0.09,2.12),body,Basis(Vector3.RIGHT,0.09),false)
	for s:float in [-1.0,1.0]:
		for at in [0.4,1.5]:
			b._beam(Vector3(at,1.42,s),Vector3(at-0.08,2.33,s),0.085,body)
	for k in 9:
		b._box(Vector3(2.75,1.15,(k-4)*0.136),Vector3(0.04,0.55,0.084),SOOT,Basis.IDENTITY,false)
	b._begin("倾覆的货斗",0.36)
	for s:float in [-1.0,1.0]:
		for i in 3:
			b._box(Vector3(-1.2,0.99+i*0.21,s),Vector3(3,0.18,0.09),TIMBER.darkened(i*0.14),Basis(Vector3.BACK,0.035*s))
		for i in 4:
			b._beam(Vector3(-2.54+0.86*i,0.74,s),Vector3(-2.54+0.86*i,1.61,s*1.07),0.09,body)

static func _block(b,kind:String,v:int):
	var burnt:=kind=="ruin"
	var hall:=kind=="factory"
	var passage:=kind=="archway"
	var w:=22.0 if hall else 16.0
	var levels:=2 if hall else 4+int(v==2 and not burnt)
	var story:=4.6 if hall else 3.52
	var sill:=4.42 if passage else story
	var ridge:=sill+(levels-1)*story
	var coat:Color=([Color("ae7351"),Color("975741"),Color("82543c")] if hall else [Color("baaa8b"),Color("a89a85"),Color("a68066")])[v]
	if burnt:coat=coat.darkened(0.34)
	for side in 4:
		var rot:=Basis(UP,PI*0.5*side)
		var horizontal:=side%2==0
		var span:=w if horizontal else 13.0
		var depth:float=(13.0 if horizontal else w)*0.5-0.22
		var count:=3 if horizontal and (passage or hall) else (4 if horizontal else 3)
		for bay in count:
			var opening:=horizontal and (passage or hall) and bay==1
			var width:=span/count
			var x:float=(bay+0.5)*width-span*0.5
			if count==3 and horizontal:
				width=5.6 if opening else (span-5.6)*0.5
				x=(bay-1)*(2.8+(span-5.6)*0.25)
			var mid:=rot*Vector3(x,0,depth)
			var n:=levels if not burnt else (bay*3+side*2+v*3+1)%5
			var bottom:=sill if opening else -0.22
			var h:=sill+(n-1)*story if n>0 else 0.58
			var tint:=coat.darkened(0.035*((side+bay)%3))
			b._begin("过街拱梁" if opening else ("临街墙段" if horizontal else "侧墙"),0.97 if not burnt else 0.53,"truss" if opening else "wall")
			b._box(mid+UP*((bottom+h)*0.5),Vector3(width,h-bottom,0.44),tint,rot)
			var face:=mid+rot*Vector3(0,0,0.234)
			if not opening:b._box(face+UP*0.25,Vector3(width,0.57,0.26),tint.darkened(.42),rot,false)
			if n<levels:
				for j in 7:
					var edge:=rot*Vector3((j-3)*width/7,h+0.09,0)
					b._box(mid+edge,Vector3(width/7,0.34+0.98*absf(sin(j+bay)),0.47),BRICK.darkened(.14),rot,false)
				b._box(mid+rot*Vector3(0,0.24,-0.94),Vector3(width,0.53,2),SOOT,rot*Basis(Vector3.RIGHT,0.15),false)
			for floor_num in range(1 if opening else 0,n):
				var y:=0.0 if floor_num==0 else sill+(floor_num-1)*story
				var at:=face+UP*y
				var door:=floor_num==0 and bay==1 and horizontal
				var glass:=Color("1e1c18") if burnt or door else Color("343535")
				var base:=0.09 if door else 0.92
				var pane:=width*(0.72 if hall else 0.44)
				var height:=story-0.71
				var dx:=rot.x*pane*0.5
				b._face(at-dx+UP*base,at+dx+UP*base,at+dx+UP*height,at-dx+UP*height,glass)
				b._detail=true
				if not burnt:
					for j in (3 if hall else 1):
						b._box(at+rot*Vector3((j-1)*pane*0.27 if hall else 0.0,(height+base)*0.5,0.028),Vector3(0.09,height-base,0.082),tint.darkened(0.36),rot)
					b._box(at+rot*Vector3(0,height-0.52,0.026),Vector3(pane,0.09,0.09),tint.darkened(0.28),rot)
					if side%2==0 and v==2 and floor_num in [1,2] and bay==1 and not hall and not opening:
						b._box(at+rot*Vector3(0,0.38,0.51),Vector3(3.54,0.26,1.27),GREY,rot)
						for j in 7:b._box(at+rot*Vector3((j-3)*0.54,0.94,1.12),Vector3(0.067,1,0.067),SOOT,rot)
						b._box(at+rot*Vector3(0,1.42,1.12),Vector3(3.5,0.07,0.07),SOOT,rot)
				b._box(at+UP*(base-0.05),Vector3(pane+0.31,0.14,0.31),tint.lightened(0.13),rot)
				b._box(at+UP*(height+0.14),Vector3(pane+0.37,0.17,0.21),tint.lightened(0.08),rot)
				b._box(at+UP*(story-0.1),Vector3(width,0.13,0.15),tint.darkened(0.13),rot)
				b._detail=false
	if burnt:
		for j in 2:
			var x:=4.0 if j==0 else -4.0
			b._begin("裸露楼板",0.36,"truss")
			b._box(Vector3(x,3.51,0.6),Vector3(7.9,0.32,7.4),GREY,Basis(Vector3.BACK,0.11*x))
			for i in 4:b._beam(Vector3(x-2.7+i*1.5,1,-4),Vector3(x-2.8+i*1.5,4.1,2),0.18,TIMBER)
		return
	for k in 2:
		var sign_:float=1.0 if k==0 else -1.0
		b._begin("承重楼板",0.75,"truss")
		b._box(Vector3(w*sign_*0.25,sill+0.13,0),Vector3(w*0.5,0.26,12.98),GREY)
		b._begin("斜屋顶",0.57,"roof")
		var pitch:=0.31 if v!=1 else 0.20
		b._box(Vector3(0,ridge+tan(pitch)*3.25,sign_*3.25),Vector3(w+0.5,0.3,7/cos(pitch)),CLAY.darkened(0.19) if v==0 else ZINC,Basis(Vector3.RIGHT,sign_*pitch))
		b._box(Vector3(sign_*w*0.26,ridge+1.65,sign_*3.1),Vector3(1.04,3.68,0.85),BRICK)
		for sx:float in [-1.,1.]:
			var edge:=Vector3(sx*w*0.5,ridge,0)
			var a:=edge+Vector3.BACK*6.5*sign_
			var peak:=edge+UP*tan(pitch)*6.5
			b._tri(edge,a,peak,coat)
			b._tri(edge,peak,a,coat)

func support(site:Dictionary,impact:Vector3)->int:
	var alive:=0
	var supports:=0
	var doomed:=[]
	for p in site.parts:
		if p.role=="wall":
			supports+=1
			if not p.dead:alive+=1
	if alive<=supports*0.38:
		for p in site.parts:
			if not p.dead:doomed.append(p)
		site.dead=true
	else:
		for p in site.parts:
			if p.dead or p.role=="wall":continue
			var held:=false
			for q in site.parts:
				if not q.dead and q.role=="wall" and q.bounds.grow(.19).intersects(p.bounds):
					held=true
					break
			if not held:doomed.append(p)
	for p in doomed:f._break(site,p,impact,.52)
	return doomed.size()

func mark(site:Dictionary):
	var radius:=9 if site.kind in ["factory","tenement","ruin","archway"] else 3
	var cell:=Vector2i(floori(site.pos.x/16),floori(site.pos.z/16))
	for x in range(-1,2):
		for z in range(-1,2):
			var sector:=cell+Vector2i(x,z)
			if not rubble.has(sector):rubble[sector]={}
			rubble[sector][site.id]=Vector4(site.pos.x,site.pos.z,radius*radius,0.51 if site.dead else 0.78)

func speed(p:Vector3)->float:
	var patches=rubble.get(Vector2i(floori(p.x/16),floori(p.z/16)))
	if patches==null:return 1.0
	var result:=1.0
	for data:Vector4 in patches.values():
		if Vector2(p.x-data.x,p.z-data.y).length_squared()<data.z:result=minf(result,data.w)
	return result

func attach(site:Dictionary,key:String,allow:bool):
	if not allow:return
	var p:Vector3=site.pos
	var cell:=Vector2i(floori(p.x/226),floori(p.z/226))
	var group_key:=key+str(cell)
	if not groups.has(group_key):groups[group_key]=[]
	groups[group_key].append(site)

func finish():
	for ids:Array in groups.values():
		if ids.size()<2:continue
		var group:=MultiMeshInstance3D.new()
		var batch:=MultiMesh.new()
		batch.transform_format=MultiMesh.TRANSFORM_3D
		batch.mesh=ids[0].node.mesh
		batch.instance_count=ids.size()
		group.multimesh=batch
		group.material_override=facade
		group.visibility_range_end=ids[0].node.visibility_range_end
		group.cast_shadow=ids[0].node.cast_shadow
		f.add_child(group)
		for i in ids.size():
			var s:Dictionary=ids[i]
			batch.set_instance_transform(i,s.frame)
			s.batch=batch
			s.slot=i
			s.node.hide()
	groups.clear()

func detach(site:Dictionary):
	if site.has("batch"):
		var x:Transform3D=site.frame
		x.origin.y-=450
		site.batch.set_instance_transform(site.slot,x)
		site.erase("batch")
		site.node.show()
