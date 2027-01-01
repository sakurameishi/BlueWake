extends Node3D
## Static masonry and waterways share the same map anchors as East.solids.
## Breakable housing and field positions are handled by Fortifications.
const East=preload("res://east_layout.gd")
const Berlin=preload("res://berlin_layout.gd")
# Simplified river continuations outside the playable bounds. Prevent the
# scenery skyline from stepping across the Spree during an aircraft pass.
const EAST_BANK:=[Vector2(415,-98),Vector2(567,-175),Vector2(631,-227),Vector2(734,-322),
	Vector2(829,-400),Vector2(907,-415),Vector2(1056,-431),Vector2(1300,-404),Vector2(1800,-240)]
const WEST_BANK:=[Vector2(-975,-35),Vector2(-1067,48),Vector2(-1154,111),Vector2(-1270,135),
	Vector2(-1450,118),Vector2(-1660,46),Vector2(-2050,70)]
var ground
var city:=false
var rng:=RandomNumberGenerator.new()
var material:=StandardMaterial3D.new()
var vertices:=PackedVector3Array()
var normals:=PackedVector3Array()
var colors:=PackedColorArray()
var indexes:=PackedInt32Array()
var origin:=Transform3D.IDENTITY
var up:=Vector3.UP
var _landmark_id:=-1

func build(code:String,terrain):
	ground=terrain
	city=code=="berlin"
	name="Spreebogen" if city else "Oderbruch"
	rng.seed=19450430 if city else 19450416
	material.vertex_color_use_as_albedo=true
	material.vertex_color_is_srgb=true
	material.roughness=0.92
	var atlas:Texture2D
	if "_earth" in ground:
		atlas=ground._earth.get_shader_parameter("grain")
	if atlas!=null and city:
		var wall:=ShaderMaterial.new()
		wall.shader=preload("res://east_stone.gdshader")
		wall.set_shader_parameter("grit",atlas)
		_stone=wall
		_dressing=wall.duplicate()
		_dressing.set_shader_parameter("street",true)

	if city:
		_waterways()
		_reichstag()
		_opera()
		_station()
		_offices()
		_gate()
		_shelling()
		_city_dressing()
		_sidings()
		_debris()
		_tiergarten()
		_station_forecourt()
	else:
		_village()
		_tracks()
		_hinterland()
	_flush("Verge")
	if atlas!=null:_haze(atlas)

# Builder with one draw per landmark. Windows are inset-tone panels rather
# than individual nodes. A second index set discards trim at distance.
const STONE:=Color("ac9c80")
const ASH:=Color("716557")
const BURNT:=Color("443d37")
const DARK:=Color("262523")
const BRICK:=Color("864f37")
const ZINC:=Color("45484a")
const CREAM:=Color("cabb98")
const BRONZE:=Color("45453d")
const OCHRE:=Color("876843")
var sparse:=PackedInt32Array()
var detail:=false
var _stone:Material
var _dressing:ShaderMaterial
var _holes:Image
var _cutout:ImageTexture
const STREET_MIN:=Vector2(-1280,-1280)
const SAMPLE:=2.0
const SIDE:=1024
var _upload_queued:=false

# Static street dressing is batched. Excavate road edges, street furniture
# and scattered bricks without rebuilding every kerb when a bomb lands.
func excavate(center:Vector2,radius:float):
	if _dressing==null or not Rect2(STREET_MIN,Vector2.ONE*SIDE*SAMPLE).grow(radius).has_point(center):return
	if _holes==null:
		_holes=Image.create_empty(SIDE,SIDE,false,Image.FORMAT_R8)
		_cutout=ImageTexture.create_from_image(_holes)
		_dressing.set_shader_parameter("street_mask",_cutout)
	var uv:=(center-STREET_MIN)/SAMPLE
	var r:=(radius+1.0)/SAMPLE
	for y in range(maxi(0,floori(uv.y-r)),mini(SIDE,ceili(uv.y+r))):
		var dy:=float(y)+.5-uv.y
		var dx:=sqrt(maxf(.0,r*r-dy*dy))
		var left:=maxi(0,floori(uv.x-dx))
		var right:=mini(SIDE,ceili(uv.x+dx))
		if right>left:_holes.fill_rect(Rect2i(left,y,right-left,1),Color.WHITE)
	if not _upload_queued:
		_upload_queued=true
		_upload.call_deferred()

func _upload():
	_upload_queued=false
	_cutout.update(_holes)

func _flush(label:String,shadows:=true,limit:=0.0):
	origin=Transform3D.IDENTITY
	detail=false
	var group_id:=_landmark_id
	_landmark_id=-1
	if indexes.is_empty():return
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_INDEX]=indexes
	var lod:={}
	if sparse.size()<indexes.size() and not sparse.is_empty():lod[4.0]=sparse
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lod)
	var piece:=MeshInstance3D.new()
	if group_id>=0:piece.set_meta("berlin_id",group_id)
	piece.name=label
	piece.mesh=mesh
	piece.material_override=_stone if _stone!=null and shadows else material
	if _dressing!=null and not shadows and limit>0 and group_id<0 and label!="Stadtbahn":
		piece.material_override=_dressing
	if label.begins_with("City silhouette"):
		var facade:=ShaderMaterial.new()
		facade.shader=preload("res://east_blocks.gdshader")
		piece.material_override=facade
	if not shadows:piece.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if limit>0:
		piece.visibility_range_end=limit
		piece.visibility_range_end_margin=30
	add_child(piece)
	vertices=PackedVector3Array()
	normals=PackedVector3Array()
	colors=PackedColorArray()
	indexes=PackedInt32Array()
	sparse=PackedInt32Array()

func _ground(p:Vector2,e:=0.0)->Vector3:
	var v:=Vector3(p.x,0,p.y)
	v.y=ground.height_at(v+ground.position)+e
	return v

func _anchor(p:Vector2,yaw:float):
	origin=Transform3D(Basis(Vector3.UP,yaw),_ground(p))

func _landmark(i:int):
	var s:Array=East.CITY[i] if city else East.COUNTRY[i]
	if city:_landmark_id=0 if i==1 else (4 if i==5 else i)
	_anchor(s[0],s[2])

func _face(a:Vector3,b:Vector3,c:Vector3,d:Vector3,color:Color):
	var i:=vertices.size()
	var normal:=origin.basis*((c-a).cross(d-b)).normalized()
	# Brick piles, broken crowns and gables terminate at a single apex.
	# Do not send a second, degenerate triangle to the renderer.
	var tri:=c==d
	for v in ([a,b,c] if tri else [a,b,c,d]):
		vertices.append(origin*v)
		normals.append(normal)
		colors.append(color)
	var rect:=PackedInt32Array([i,i+2,i+1] if tri else [i,i+2,i+1,i,i+3,i+2])
	indexes.append_array(rect)
	if not detail:sparse.append_array(rect)

func _box(p:Vector3,size:Vector3,color:Color,basis:=Basis.IDENTITY):
	var a:=basis.x*size.x*0.5
	var b:=basis.y*size.y*0.5
	var c:=basis.z*size.z*0.5
	var hi:=p+b
	var lo:=p-b
	_face(hi-a+c,hi+a+c,hi+a-c,hi-a-c,color.lightened(0.042))
	_face(lo-a-c,lo+a-c,lo+a+c,lo-a+c,color.darkened(0.26))
	_face(lo-a+c,lo+a+c,hi+a+c,hi-a+c,color)
	_face(lo+a-c,lo-a-c,hi-a-c,hi+a-c,color)
	_face(lo+a+c,lo+a-c,hi+a-c,hi+a+c,color)
	_face(lo-a-c,lo-a+c,hi-a+c,hi-a-c,color)

func _beam(a:Vector3,b:Vector3,w:float,c:Color,h:=-1.0):
	var x:=a.direction_to(b)
	var z:=x.cross(up if absf(x.y)<0.98 else Vector3.FORWARD).normalized()
	_box((a+b)*0.5,Vector3(a.distance_to(b),w if h<0 else h,w),c,Basis(x,z.cross(x),z))

func _column(p:Vector3,height:float,r:float,c:Color):
	var arm:=Vector3.RIGHT*r
	for n in 10:
		var next:=arm.rotated(up,TAU/10)
		_face(p+arm,p+next,p+next*0.91+up*height,p+arm*0.91+up*height,c)
		arm=next
	_box(p+up*0.5,Vector3(r*2.64,1,r*2.64),c)
	_box(p+up*(height-0.56),Vector3(r*2.58,1.12,r*2.58),c.lightened(0.09))
	detail=true
	for y in [1.26,height-1.25]:
		_box(p+up*y,Vector3(2.18*r,0.27,r*2.18),c)
	detail=false

func _roof(p:Vector3,w:float,d:float,h:float,c:Color):
	var x:=Vector3.RIGHT*w*0.5
	var z:=Vector3.BACK*d*0.5
	var t:=up*h
	_face(p-x+z,p+x+z,p+x+t,p-x+t,c)
	_face(p+x-z,p-x-z,p-x+t,p+x+t,c)
	_face(p-x-z,p-x+z,p-x+t,p-x+t,c.lightened(0.12))
	_face(p+x+z,p+x-z,p+x+t,p+x+t,c.lightened(0.12))

func _windows(start:Vector3,dir:Vector3,n:int,spacing:float,width:float,height:float,trim:bool):
	var forward:=dir.cross(up)
	var x:=dir*width*0.5
	var y:=up*height*0.5
	var state:=detail
	for i in n:
		var p:=start+dir*spacing*i
		var c:=DARK.lerp(ASH,rng.randf_range(-0.20,0.37))
		if trim:
			detail=true
			var a:=x+dir*0.24
			var b:=y+up*0.18
			var f:=p-forward*0.078
			_face(f-a-b,f+a-b,f+a+b,f-a+b,STONE.darkened(0.20))
		detail=false
		_face(p-x-y,p+x-y,p+x+y,p-x+y,c)
		if not trim:continue
		detail=true
		if rng.randf()>0.4:
			var bar:=dir*0.057
			var f:=p+forward*0.034
			_face(f-bar-y,f+bar-y,f+bar+y,f-bar+y,ASH)
			var rail:=up*0.084
			f+=y*0.39+forward*0.022
			_face(f-x-rail,f+x-rail,f+x+rail,f-x+rail,STONE.darkened(0.25))
		if rng.randf()>0.74:
			_box(p+y+up*0.31,Vector3(absf(dir.x)*width+0.44,0.31,absf(dir.z)*width+0.44),STONE)
	detail=state

func _wallblock(p:Vector3,size:Vector3,floors:int,c:Color,trim:=true):
	var w:=size.x
	var d:=size.z
	var h:=size.y
	var mx:=maxi(1,floori(w/4.8))
	var mz:=maxi(1,floori(d/4.8))
	_box(p+up*(h*0.5-0.35),Vector3(w,h+0.7,d),c)
	_box(p+up*(h-0.42),Vector3(w+1.1,0.94,d+1.1),c.lightened(0.08))
	_box(p+up*1.1,Vector3(w+0.64,2.4,d+0.64),ASH)
	_box(p+up*(h+0.2),Vector3(w-0.67,0.6,d-0.67),BURNT)
	for k in floors:
		var y:float=(k+0.5)*(h-3)/floors+1.96
		if k>0 and trim:
			_box(p+up*(y-h/floors*0.46),Vector3(w+0.6,0.29,d+0.6),c.lightened(0.045))
		for s:float in [-1.0,1.0]:
			var along:=Vector3.RIGHT*s
			var side:=Vector3.FORWARD*s
			var f:=p+up*y-side*(d/2+0.14)-along*(w/2-w/(2*mx))
			_windows(f,along,mx,w/mx,minf(2.15,w/mx*0.55),h/floors*0.47,trim)
			f=p+up*y+along*(w/2+0.14)-side*(d/2-d/(2*mz))
			_windows(f,side,mz,d/mz,minf(2.15,d/mz*0.55),h/floors*0.47,trim)

func _pediment(p:Vector3,w:float,h:float,d:float,c:Color):
	# Gable over an entrance on the west wall.
	var left:=Vector3.FORWARD*w*0.5
	var peak:=p+up*h
	var inset:=Vector3.RIGHT*d
	_face(p+left,p-left,peak,peak,c.darkened(0.18))
	_face(p+left,peak,peak+inset,p+left+inset,c)
	_face(peak,p-left,p-left+inset,peak+inset,c)
	_beam(p+left,peak,0.83,c)
	_beam(peak,p-left,0.83,c)
	_beam(p+left,p-left,0.97,c)

func _reichstag():
	_landmark(0)
	_wallblock(Vector3.ZERO,Vector3(95.0,24.8,135.0),3,STONE.darkened(0.08))
	_box(Vector3(0,25.2,0),Vector3(96,1,136),CREAM.darkened(0.09))
	# Corner pavilions, parapet caps and bomb-blackened upper floors.
	for sx:float in [-1.0,1.0]:
		for sz:float in [-1.0,1.0]:
			var p:=Vector3(sx*39,0,sz*57)
			_wallblock(p,Vector3(20,31,22),4,STONE.darkened(0.10 if sx!=sz else 0.24))
			for i in 4:
				var c:=p+Vector3((i%2*2-1)*8.1,32.3,(-1 if i<2 else 1)*9.1)
				_box(c,Vector3(2.75,3.7,2.75),STONE)
				_box(c+up*2.1,Vector3(2.98,0.85,2.98),CREAM)
			for dz:float in [-9.4,9.4]:
				_box(p+Vector3(sx*10.28,15.7,dz),Vector3(1.2,28.4,1.41),STONE)
			_box(p+up*31.55,Vector3(14,1.18,15),BURNT)
	for i in 13:
		_box(Vector3(-64+i*0.6,0.15*i,0),Vector3(2.0,0.36,48),STONE.darkened(0.18))
	_box(Vector3(-52.2,0.94,0),Vector3(11.2,2.05,48.0),ASH)
	for j in 6:
		_column(Vector3(-56.7,1.94,-20+j*8),19.65,1.11,CREAM.darkened(0.10))
	_box(Vector3(-52.97,22.73,0),Vector3(11.58,2.61,47.9),STONE)
	_pediment(Vector3(-58.5,24.1,0),46.9,6.2,11.0,CREAM)
	for j in 3:
		_box(Vector3(-48.3,6.2,-8+8*j),Vector3(1.02,8.82,4.7),DARK)
	for s:float in [-1.0,1.0]:
		for i in 4:
			_box(Vector3(-47.9,13.1,s*(27.2+5.6*i)),Vector3(1.17,23.6,1.65),STONE)
	# Wallot-era iron shell in ruins. A broken rectangular roof lantern,
	# ragged surviving ribs and missing panels replace any modern glass dome.
	_box(Vector3(1,28.5,0),Vector3(34,6,39),ASH)
	_box(Vector3(1,32,0),Vector3(34.7,1.0,39.8),ZINC)
	for i in 11:
		var y:=i*0.1
		var a:=Vector3(1+(y-0.5)*34,32.3,0)
		var b:=Vector3(1,32.4,(y-0.5)*39)
		for s:float in [-1.0,1.0]:
			var p:=a+Vector3.BACK*s*19.5
			var q:=b+Vector3.RIGHT*s*17
			var t:=a*Vector3(0.87,1,0)+Vector3(0,10,s*14.0)
			var u:=b*Vector3(0,1,0.85)+Vector3(s*12.5,10,0)
			_beam(p,t,0.43,DARK)
			_beam(q,u,0.45,ZINC)
			if rng.randf()<0.73:_beam(t,t*Vector3(0.7,1,0.7)+up*4.5,0.4,ZINC)
			if rng.randf()<0.63:_beam(u,u*Vector3(0.7,1,0.7)+up*4.4,0.4,DARK)
			if i==0:
				_beam(Vector3(1+s*12.5,42.6,-14),Vector3(1+s*12.5,42.6,14),0.55,ZINC)
				_beam(Vector3(-12.5,42.5,s*14),Vector3(13.5,42.5,s*14),0.55,ZINC)
	_flush("Reichstagsgebäude")

func _opera():
	_landmark(2)
	# Shell of the damaged Kroll complex. The arcades face the square.
	_wallblock(Vector3(-13,0,-4),Vector3(59,15.5,77),3,ASH)
	for s:float in [-1.0,1.0]:
		var p:=Vector3(2,0,43*s)
		_wallblock(p,Vector3(89,10.8 if s<0 else 8.6,19),2,Color("9d745a"))
		for i in 13:
			var x:float=-35+i*6
			var h:=rng.randf_range(0.6,3.9)
			_box(p+Vector3(x,10.4+h*0.5,-8*s),Vector3(5,h,1.1),BRICK.darkened(0.16))
			if i%2==0:_beam(p+Vector3(x,10,-9),p+Vector3(x-3,13,9),0.44,BURNT)
		_wallblock(Vector3(32,0,s*31),Vector3(27,16,18),3,BRICK)
	_box(Vector3(17,5.8,0),Vector3(2,12,58),DARK)
	_box(Vector3(28,11.6,0),Vector3(19,1,47),BRICK)
	for i in 10:
		_column(Vector3(37,0,-22+i*4.9),11.2,0.65,ASH.lightened(0.18))
	for i in 7:
		var e:float=-31+8.8*i
		var c:=Vector3(-11,22,e)
		_beam(Vector3(-41,15.7,e),c,0.53,BURNT)
		if i!=2 and i!=3:_beam(Vector3(17,15.7,e),c,0.63,BURNT)
	_flush("Krolloper")

func _offices():
	_landmark(3)
	_wallblock(Vector3.ZERO,Vector3(117,19.5,72),4,Color("8d7b65"))
	for s:float in [-1.0,1.0]:
		_wallblock(Vector3(50*s,0,-28),Vector3(17.8,23.5,18.5),4,ASH)
		_roof(Vector3(50*s,23.9,-28),20,20,4.4,ZINC)
	for j in 19:
		var x:float=6.0*(j-9)
		if absi(j-9)<3:continue
		_box(Vector3(x,10.7,-36.4),Vector3(1.05,16.0,1.2),STONE)
		if j%3==0:_box(Vector3(x,21,-34),Vector3(3.4,3.6,1.3),BURNT)
	_box(Vector3(0,12,-36.2),Vector3(28,24,3),ASH)
	_windows(Vector3(10.5,13,-37.9),Vector3.LEFT,6,4.2,2.9,8.2,true)
	_box(Vector3(0,3.27,-37.9),Vector3(8,6.55,0.72),DARK)
	_box(Vector3(0,23,-37.7),Vector3(30,1.1,1.1),STONE)
	for s:float in [-1.0,1.0]:
		_box(Vector3(11*s,8,-37.81),Vector3(0.9,15,0.8),ASH)
	_flush("Reichsinnenministerium")
	_landmark(7)
	_wallblock(Vector3.ZERO,Vector3(45,16.8,37),3,Color("a08e74"))
	_roof(Vector3(0,17.2,0),44.8,36.9,4.4,Color("6f5648"))
	_flush("Schweizerische Gesandtschaft")

func _station():
	_landmark(4)
	for s:float in [-1.0,1.0]:
		_wallblock(Vector3(s*48,0,-8),Vector3(10,14,181),2,BRICK.darkened(0.18),false)
		_box(Vector3(s*40,0.5,0),Vector3(12,1.5,181),ASH)
	for i in 11:
		var p:=Vector3(-44,14,i*18-95)
		for j in 10:
			var f:float=(j+1)/10.0
			var q:=Vector3(-44+88*f,14+20*sin(f*PI),p.z)
			if (j>0 and j<9) and (i==2 or i==7):break
			_beam(p,q,0.56,BURNT)
			if j%2==0:_beam(p,p+Vector3.BACK*18,0.39,ZINC)
			p=q
	_landmark(5)
	for s:float in [-1.0,1.0]:
		_wallblock(Vector3(s*46,0,0),Vector3(48,19.5,26),3,STONE)
		_wallblock(Vector3(s*62,0,0),Vector3(17,24.8,27.6),4,ASH)
		_roof(Vector3(s*62,25,0),17,26,4.6,ZINC)
		_box(Vector3(s*24,12,10),Vector3(6.4,25,8),STONE)
		_box(Vector3(s*24,24.8,10),Vector3(7.1,1.34,8.7),CREAM)
	_box(Vector3(0,5,10),Vector3(48,8,7),BURNT)
	for i in 19:
		var p:=Vector3(-22+i*2.42,7.0,13.5)
		var h:=sqrt(maxf(0,22.0*22.0-p.x*p.x))
		_box(p+up*h*0.5,Vector3(0.34,h+0.12,0.47),ZINC)
		var end:=Vector3(p.x+2.42,7+sqrt(maxf(0,484-(p.x+2.42)*(p.x+2.42))),13.5)
		_beam(p+up*h,end,1.5,ASH)
	for j in 9:
		_box(Vector3(j*4.9-19.6,4.6,13.8),Vector3(3.1,8,0.57),DARK)
	_flush("Lehrter Bahnhof")

func _gate():
	_landmark(6)
	# The gate lost most of the Quadriga in 1945.
	for sx:float in [-1.0,1.0]:
		for j in 6:
			var z:float=(j-2.5)*7.2+(0.7 if j>=3 else -0.7)
			_column(Vector3(4.4*sx,0,z),15.1,0.91,STONE)
	for j in 6:
		var z:float=(j-2.5)*7.2+(0.7 if j>=3 else -0.7)
		_box(Vector3(0,7.2,z),Vector3(7.9,14.7,0.65),ASH)
	_box(Vector3(0,16.8,0),Vector3(12.5,4.2,44),STONE)
	_box(Vector3(0,19.2,0),Vector3(13.3,0.84,45.2),CREAM)
	_box(Vector3(0,20.6,0),Vector3(11.8,2.4,39),ASH)
	for s:float in [-1.0,1.0]:
		_box(Vector3(0,6,26.2*s),Vector3(10.8,12.2,12),STONE)
		_box(Vector3(0,12.2,26.2*s),Vector3(12,0.92,12.8),CREAM)
	for i in 7:
		var z:=rng.randf_range(-4.3,4.3)
		var h:=rng.randf_range(1,2.9)
		_beam(Vector3(-1,21.4,z),Vector3(1.2,21.4+h,z-0.7),0.43,BRONZE)
	_flush("Brandenburger Tor")

func _ripple(v1:Vector3,v2:Vector3,v3:Vector3,v4:Vector3):
	if (v2-v1).cross(v3-v2).y<0:
		_face(v4,v3,v2,v1,Color.WHITE)
	else:_face(v1,v2,v3,v4,Color.WHITE)

func _waterways():
	var left:=East.bank(1)
	var right:=East.bank(-1)
	for i in range(1,left.size()):
		_ripple(_ground(left[i-1],0.053),_ground(left[i],0.053),_ground(right[i],0.053),_ground(right[i-1],0.053))
	for i in range(1,East.HARBOUR.size()):
		var a:Array=East.HARBOUR[i-1]
		var b:Array=East.HARBOUR[i]
		_ripple(_ground(a[0],0.052),_ground(a[1],0.052),_ground(b[1],0.052),_ground(b[0],0.052))
	for channel in [EAST_BANK,WEST_BANK]:
		var l:Vector2=left[-1] if channel==EAST_BANK else right[0]
		var r:Vector2=right[-1] if channel==EAST_BANK else left[0]
		for i in range(1,channel.size()):
			var a:Vector2=channel[i-1]
			var b:Vector2=channel[i]
			var side:=a.direction_to(b).orthogonal()
			var n:=ceili(a.distance_to(b)/26)
			for k in n:
				var p:=a.lerp(b,(k+1.0)/n)
				var nl:=p+side*30.0
				var nr:=p-side*30.0
				_ripple(_ground(l,0.092),_ground(nl,0.092),_ground(nr,0.092),_ground(r,0.092))
				l=nl
				r=nr
	_flush("Spree",false)
	var water:=ShaderMaterial.new()
	water.shader=preload("res://east_river.gdshader")
	water.set_shader_parameter("bridge_center",East.BRIDGE)
	water.set_shader_parameter("bridge_axis",East.BRIDGE_AXIS)
	get_child(-1).material_override=water
	for s in 2:
		for i in range(1,East.HARBOUR.size()):
			var a:=_ground(East.HARBOUR[i-1][s])
			var b:=_ground(East.HARBOUR[i][s])
			_beam(a,b,1.0,ASH,1.8)
	for side:PackedVector2Array in [left,right]:
		for i in range(1,side.size()):
			if side==left and i in [12,13]:continue
			var a:=_ground(side[i-1])
			var b:=_ground(side[i])
			var n:=ceili(a.distance_to(b)/4.4)
			for j in n:
				var p:=a.lerp(b,float(j)/n)
				var q:=a.lerp(b,float(j+1)/n)
				if absf((Vector2(p.x,p.z)-East.BRIDGE).cross(East.BRIDGE_AXIS))<16:continue
				var h:=rng.randf_range(0.54,1.21) if j%8 else 0.32
				_beam(p+up*(h*0.41),q+up*(h*0.41),0.64,ASH,h)
				if j%3==0:_box(p+up*0.55,Vector3(0.87,1.2,0.9),STONE)
	_flush("Spreeufer")
	_anchor(East.BRIDGE,-East.BRIDGE_AXIS.angle())
	_box(Vector3(0,0.05,0),Vector3(83,0.14,22.4),Color("61574a"))
	for s:float in [-1.0,1.0]:
		var stone:=Color("925b46")
		_box(Vector3(0,0.18,9*s),Vector3(85,0.37,4.5),Color("8e8071"))
		_box(Vector3(0,0.64,s*10.6),Vector3(87,0.98,1),stone)
		_box(Vector3(0,1.22,s*10.6),Vector3(87,0.3,1.16),Color("b38e78"))
		for j in 4:
			var x:float=-39+26*j
			var p:=Vector3(x,0,10.9*s)
			_box(p+up,Vector3(3.18,2.4,1.86),stone)
			_box(p+up*2.26,Vector3(3.46,0.38,2.15),STONE)
			_box(p+up*2.94,Vector3(2.55,1.0,1.68),stone.darkened(0.14))
			_box(p+up*3.57,Vector3(2.89,0.44,1.98),STONE.darkened(0.10))
			if j==2 and s<0:continue
			_column(p+up*3.7,1.1,0.38,BRONZE)
			_beam(p+up*4.88,p+up*5.45+Vector3(-0.25,0,s*0.83),0.23,BRONZE)
			if j==0 or j==3:
				_beam(p+up*4.69,p+up*5.1+Vector3(0.94,0,-s*0.74),0.22,BRONZE)
		detail=true
		for j in 48:
			var p:=Vector3(-39+j*1.65,0.85,s*10.049)
			_box(p,Vector3(1.13,0.41,0.18),stone.darkened(0.24))
		detail=false
	_flush("Moltkebrücke")
	_cuttings(East.CUTS,5.1)

func _cuttings(cuts:Array,radius:float):
	# Keep the dark channel just above the triangulated ground and mound its
	# spoil on either bank. Both tanks and pathfinding have to use the gaps.
	for segment in cuts:
		var a:Vector2=segment[0]
		var b:Vector2=segment[1]
		var n:=ceili(a.distance_to(b)/(7.4 if city else 5.0))
		var side:=a.direction_to(b).orthogonal()
		for i in n:
			var p:=a.lerp(b,float(i)/n)
			var q:=a.lerp(b,float(i+1)/n)
			var z:=radius*side
			var c:=Color("3b433e").lerp(BURNT,rng.randf_range(0.0,0.33))
			_face(_ground(p-z,0.12),_ground(q-z,0.12),_ground(q+z,0.12),_ground(p+z,0.12),c)
			var high:=rng.randf_range(0.43,0.9) if city else rng.randf_range(0.24,0.59)
			for s:float in [-1.0,1.0]:
				var d:=side*radius*s
				var v:=_ground(p+d)
				var w:=_ground(q+d)
				_beam(v+up*(high*0.32),w+up*(high*0.32),1.16,Color("5b4735"),high*1.37)
	_flush("Waterlogged cuts",false)

func _splinters(p:Vector3,size:float):
	for i in 7:
		var offset:=Vector3(rng.randf_range(-1.7,1.7),0,rng.randf_range(-1.4,1.4))
		var s:=Vector3(rng.randf_range(0.4,1.75),rng.randf_range(0.35,0.93),rng.randf_range(0.53,1.5))
		var b:=Basis.from_euler(Vector3(rng.randf_range(-0.5,0.5),i*1.47,rng.randf_range(-0.44,0.47)))
		_box(p+offset*size,s*size,BRICK.lerp(ASH,rng.randf_range(0.25,1.0)),b)
	_beam(p+Vector3(-2,0.65,1)*size,p+Vector3(1.7,0.21,-0.4)*size,size*0.22,BURNT)

func _scar(p:Vector3,r:float):
	var a:=p+Vector3.RIGHT*r
	for i in range(1,12):
		var v:=Vector3.RIGHT.rotated(up,i*TAU/11)
		var b:=p+v*r*(1.0 if i==11 else rng.randf_range(0.81,1.07))
		var c:=a.lerp(p,0.23)+up*0.22
		var d:=b.lerp(p,0.23)+up*0.22
		_face(a,b,d,c,Color("685240"))
		_face(c,d,p,p,BURNT)
		a=b

func _streetlamp(p:Vector3):
	var tilt:=Vector3(rng.randf_range(-0.33,0.12),5.1,rng.randf_range(-0.16,0.16))
	_box(p+up*0.63,Vector3(0.32,1.26,0.32),BURNT)
	_beam(p,p+tilt,0.13,BRONZE)
	_box(p+tilt,Vector3(0.46,0.64,0.46),ZINC)
	_box(p+tilt+up*0.35,Vector3(0.69,0.18,0.69),BRONZE)

func _city_dressing():
	for i in 4:
		var back:float=-570+float(i)*287
		for j in 28:
			var p:=_ground(Vector2(rng.randf_range(-889,321),rng.randf_range(back-119,back+118)))
			var at:=Vector2(p.x,p.z)
			if East.blocked("berlin",at):continue
			if j%3==0:_scar(p+up*0.12,rng.randf_range(1.5,4.9))
			else:_splinters(p,rng.randf_range(0.53,1.24))
		_flush("Broken masonry "+str(i),false,520)
	# Approach damage aligned with the same sightlines as the first assault.
	for v:Vector2 in [Vector2(-535,-588),Vector2(-559,-541),Vector2(-556,-488),Vector2(-531,-462),
			Vector2(-600,-436),Vector2(-564,-450),Vector2(-554,-401),Vector2(-439,-288),
			Vector2(-440,-267),Vector2(-396,-285),Vector2(-379,-225),Vector2(-285,-154),
			Vector2(-317,-62),Vector2(-279,-83),Vector2(-178,-28),Vector2(-83,29),
			Vector2(-68,-17),Vector2(-112,17),Vector2(14,232),Vector2(35,275)]:
		_splinters(_ground(v),rng.randf_range(0.9,1.51))
	for v in [Vector2(-558,-568),Vector2(-562,-419),Vector2(-397,-298),Vector2(-319,-180),
			Vector2(-288,-109),Vector2(-89,-89),Vector2(-113,103),Vector2(-286,103),
			Vector2(-73,225),Vector2(-110,213),Vector2(53,193)]:
		_scar(_ground(v,0.08),rng.randf_range(2.21,4.3))
	_flush("Bomb damage",false,600)
	for line:PackedVector2Array in East.roads("berlin"):
		for j in range(1,line.size()):
			var v:=line[j-1]
			var w:=line[j]
			var side:=v.direction_to(w).orthogonal()
			if v.distance_to(w)<68 or absf((v-East.BRIDGE).cross(East.BRIDGE_AXIS))<14:continue
			for s:float in [-1.0,1.0]:
				var a:=v+side*s*8.3
				var b:=w+side*s*8.3
				if not East.blocked("berlin",a) and not East.blocked("berlin",b):
					_beam(_ground(a,0.015),_ground(b,0.015),0.35,Color("776f61"),0.22)
				if s>0:continue
				var n:=maxi(1,floori(a.distance_to(b)/61.0))
				for k in n:
					var p:=a.lerp(b,(k+0.3)/n)
					if not East.blocked("berlin",p):_streetlamp(_ground(p))
	_flush("Kerbstones",false,480)
	# Ruined perimeter blocks only outside the playable sector.
	for i in 4:
		for depth in 6:
			for j in 48:
				var district:float=sin(i*6.73+depth*1.77+floorf(j/5.0)*3.61)
				var delta:float=depth*78+rng.randf_range(-8,8)+district*14
				var p:=Vector2(-1181.0+42*j,-1150.0-delta)
				if i==1:p=Vector2(421.0+delta,-1190.0+42*j)
				elif i==2:p=Vector2(-978.0-delta,-1190.0+30*j)
				elif i==3:p=Vector2(-950.0+35*j,571.0+delta)
				if not East._clear(p,[PackedVector2Array(EAST_BANK),PackedVector2Array(WEST_BANK)],75):continue
				if (i==0 and absf(p.x+303)<82) or rng.randf()<0.09:continue
				if i==3 and p.x< -160 and depth<2:continue
				if i==2 and p.y> -269:continue
				if i==3 and p.x< -301 and depth<4:continue
				p+=(Vector2.RIGHT if i==0 or i==3 else Vector2.DOWN)*sin(1.42*depth+i)*17.6
				var h:=rng.randf_range(12.0,29.2)
				var c:=Color("282422").lerp(Color("684a37"),rng.randf_range(0.13,0.91))
				var width:=rng.randf_range(29.0,47.5)
				_anchor(p,district*0.13+float(i%2)*PI/2)
				_box(up*(h*0.5),Vector3(width,h+2,37),c)
				var top:=up*(h+0.42)
				_box(top,Vector3(width+1.1,0.69,38),c.lightened(.025))
				if (j+depth)%5!=0:
					var y:=3.3+float(j%4)
					_roof(top+up*0.34,width+1.1,38,y,ZINC.darkened(.4) if j%3==0 else BRICK.darkened(.53))
					if j%2==1:_box(top+Vector3(8,y,0),Vector3(1.5,5.3,1.6),BURNT)
				else:
					_box(top+Vector3(-7,1,4),Vector3(2,2,26),BURNT)
				if j%19==3:
					var rise:=rng.randf_range(16,36)
					_box(up*(h+rise*0.5),Vector3(5,rise,4),BURNT.darkened(.32))
		_flush("City silhouette "+str(i),false)
	for pos:Vector2 in [Vector2(-617,-553),Vector2(-469,-512),Vector2(-665,-362),
			Vector2(-698,-229),Vector2(-417,-563),Vector2(-235,-153),Vector2(-260,-118),
			Vector2(-291,21),Vector2(-124,-81),Vector2(-376,-222),Vector2(-283,-319),
			Vector2(-128,64),Vector2(-100,123),Vector2(98,295),Vector2(49,185)]:
		for j in 4:
			var q:=pos+Vector2(rng.randf_range(-9,9),rng.randf_range(-5,5))
			_splinters(_ground(q),rng.randf_range(1.1,2.05))
			if j%2==0:
				var tilt:=Basis.from_euler(Vector3(0.15,rng.randf_range(0.1,0.63),0.31))
				_box(_ground(q,0.47),Vector3(3.5,0.91,0.57),ASH,tilt)
	for p:Vector2 in [Vector2(-520,-492),Vector2(-651,-421),Vector2(-636,-385),
			Vector2(-488,-478),Vector2(-394,-326),Vector2(-425,-282),Vector2(-174,-124),
			Vector2(-187,117),Vector2(42,136)]:
		for i in 8:
			var a:=_ground(p+Vector2(3.9*i,1.25*i))
			var b:=a+Vector3(3.9,0,1.25)
			var h:=rng.randf_range(0.33,1.08)
			var x:=(b-a).normalized()
			var z:=x.cross(up)
			var tint:=BRICK.lerp(ASH,.55).darkened(.21)
			_chip(a.lerp(b,.5)-up*.08,x*2.15,z*.63,h*.59,tint)
			for j in 8:
				var chip:=a.lerp(b,(j+.5)/8.)+z*sin(j*3.7+i)*.57
				var tilt:=Basis.from_euler(Vector3(.5*sin(j+i),j*.91,.28*cos(j)))
				_box(chip+up*h*.2,Vector3(.51,.26,.32),tint.lightened(j%3*.043),tilt)
	_flush("Shattered blocks",false,590)
	# Only the four corner lamps closest to the bridge still have bases.
	for side:float in [-1.0,1.0]:
		for d:float in [-1.0,1.0]:
			var q:=East.BRIDGE+East.BRIDGE_AXIS*d*48+East.BRIDGE_AXIS.orthogonal()*side*14
			_streetlamp(_ground(q))
			_splinters(_ground(q+East.BRIDGE_AXIS.orthogonal()*side*3.1),1.65)
			for i in 6:
				var r:=q+East.BRIDGE_AXIS.orthogonal()*side*(6+i*2.2)
				var b:=_ground(r)
				if i%3==0:_splinters(b,0.84)
				_beam(b,b+Vector3(0.21,1.58,-0.2),0.14,BURNT)
				var tip:=_ground(r+East.BRIDGE_AXIS.orthogonal()*side*2.2)
				_beam(b+up*1.19,tip+up*1.26,0.06,ZINC)
	_flush("Abutments",false,430)
	# Tiergarten had already lost much of its canopy.
	for j in 280:
		var p:=Vector2(rng.randf_range(-962,-216),rng.randf_range(65,608))
		if absf(p.y-245+p.x*0.064)<15 or p.x> -334:continue
		_tree(_ground(p),rng.randf_range(3.3,11.6))
	_flush("Tiergarten",false,1740)

func _village():
	_landmark(0)
	_wallblock(Vector3.ZERO,Vector3(37,15.9,16),2,Color("ab926d"),false)
	_roof(Vector3(0,16.4,0),38.2,17.1,5.1,Color("693d2e"))
	_box(Vector3(-15,14.4,0),Vector3(8,30.2,8),STONE)
	for i in 4:
		_box(Vector3(-15,24+i*2,0),Vector3(8.5,0.37,8.5),ASH)
	var p:=Vector3(-15,30,0)
	for j in 4:
		var x:=Vector3.RIGHT.rotated(up,j*PI/2)*4.4
		var z:=x.cross(up)
		_face(p-x+z,p+x+z,p+up*6,p+up*6,ZINC)
		_box(p+x*0.92-up*3.8,Vector3(0.79,3.9,0.79),DARK)
	_flush("Stadtkirche")
	_landmark(1)
	_wallblock(Vector3.ZERO,Vector3(12.6,9.3,41),2,Color("9a7353"))
	_roof(Vector3(0,9.5,0),13.2,43,3.15,Color("694940"))
	_box(Vector3(7.7,4.48,0),Vector3(5.4,0.36,41),ZINC)
	for j in 8:_box(Vector3(9.5,2.18,j*5.2-18.3),Vector3(0.25,4.43,0.25),BURNT)
	_box(Vector3(-3.4,11.68,-16.1),Vector3(1.1,5.3,1.3),BRICK)
	_flush("Bahnhof Seelow")

func _tracks():
	# Short lengths follow the same interpolated triangular ground as the
	# tread contact, rather than projecting an elevated straight railway.
	for i in range(1,East.RAIL.size()):
		var first:Vector2=East.RAIL[i-1]
		var last:Vector2=East.RAIL[i]
		var count:=ceili(first.distance_to(last)/3.5)
		var side:=first.direction_to(last).orthogonal()
		for j in count:
			var a:=first.lerp(last,float(j)/count)
			var b:=first.lerp(last,float(j+1)/count)
			if absf(a.y+109.0)<8:continue
			for offset in 2 if a.y< -221 and a.y> -649 else 1:
				var p:=a-side*6*offset
				var q:=b-side*6*offset
				var c:=ASH.lerp(BURNT,rng.randf_range(0.11,0.53))
				_beam(_ground(p,0.04),_ground(q,0.04),3.6,c,0.23)
				for s:float in [-0.72,0.72]:
					_beam(_ground(p+side*s,0.32),_ground(q+side*s,0.32),0.15,ZINC,0.17)
				detail=true
				for m in 3:
					var k:=p.lerp(q,(m+0.5)/3.0)
					_beam(_ground(k+side*1.23,0.21),_ground(k-side*1.23,0.21),0.24,BURNT,0.16)
				detail=false
		_flush("Rails "+str(i),false,780)
	_cuttings(East.DRAINS,2.92)

func _tree(p:Vector3,h:float):
	var u:=p+up*h
	var c:=BURNT.lerp(ASH,rng.randf_range(0,0.47))
	_beam(p,u,0.045*h,c)
	for i in 3:
		var x:=Vector3.RIGHT.rotated(up,i*2.12+p.x)*h*0.23
		var v:=u+up*(0.04*h*i)+x
		_beam(p.lerp(u,0.59+0.12*i),v,0.017*h,c)

func _hinterland():
	for i in range(1,East.HIGHWAY.size()):
		var v:Vector2=East.HIGHWAY[i-1]
		var w:Vector2=East.HIGHWAY[i]
		var n:=maxi(1,floori(v.distance_to(w)/53.0))
		var side:=v.direction_to(w).orthogonal()
		for j in n:
			var p:=v.lerp(w,(j+0.5)/n)
			var a:=_ground(p+side*8)
			var b:=a+up*rng.randf_range(5.0,7.1)
			if rng.randf()<0.2:b.x+=2.2
			_beam(a,b,0.21,BURNT)
			_box(b-up*0.4,Vector3(0.2,0.16,2),ASH)
			if j%3==0:_tree(_ground(p-side*10.7),rng.randf_range(5.54,9.74))
		if i%4==0:_flush("Verge "+str(i),false,820)
	_flush("Telegraph",false,875)
	for v in [Vector2(-625,-789),Vector2(-392,-618),Vector2(-509,-326),Vector2(-343,281),
			Vector2(-612,476),Vector2(326,681),Vector2(-943,-1122),Vector2(-715,1209),
			Vector2(-1253,996),Vector2(883,1224),Vector2(465,-959),Vector2(431,466)]:
		for j in 27:
			var q:Vector2=v+Vector2(rng.randf_range(-115,115),rng.randf_range(-73,73))
			_tree(_ground(q),rng.randf_range(5.1,12.5))
		_flush("Copse "+str(get_child_count()),false,1080)
	# Farm field gates and short broken timber runs at the main drainage.
	for cut in East.DRAINS:
		var p:Vector2=cut[0]
		var end:Vector2=cut[1]
		var side:=p.direction_to(end).orthogonal()
		for i in 13:
			var v:=p.lerp(end,float(i)*3/p.distance_to(end))+side*5.9
			var a:=_ground(v)
			var b:=_ground(v+p.direction_to(end)*3.0)
			if i%5==1:continue
			_box(a+up*0.57,Vector3(0.18,1.19,0.18),ASH)
			_beam(a+up,b+up,0.12,BURNT)
			if i%3!=1:_beam(a+up*0.53,b+up*0.53,0.12,ASH)
	_flush("Field gates",false,640)
	# Narrow shelterbelts follow the boundaries of the reclaimed fields.
	# Leave broad clear avenues across the lowland, especially along R1.
	var belts:=0
	for belt in [
			[-1141,-279,-423,-851],[-836,821,362,1259],[9,-1322,687,-1059],
			[1201,-1201,2398,-1352],[2097,435,2291,1221],[665,1372,1624,1283],
			[1362,-813,1903,-917],[1598,380,1686,824],[1850,-261,2224,-355],
			[378,-774,641,-813],[294,584,701,483],[-10,-660,360,-869]]:
		var a:=Vector2(belt[0],belt[1])
		var b:=Vector2(belt[2],belt[3])
		var n:=ceili(a.distance_to(b)/12.4)
		for j in n:
			var p:=a.lerp(b,(j+0.2)/n)+Vector2(rng.randf_range(-8,8),rng.randf_range(-6,6))
			_tree(_ground(p),rng.randf_range(4.2,11.7))
		belts+=1
		if belts%3==0:_flush("Shelterbelt "+str(belts),false,1690)
	_flush("Shelterbelts",false,1760)
	for site:Vector2 in [Vector2(-1528,-1240),Vector2(-1440,237),Vector2(-1613,466),Vector2(-778,-1645),
			Vector2(-302,-1646),Vector2(2113,-1681),Vector2(2631,635),Vector2(116,1666)]:
		for i in 13:
			var p:=site+Vector2(rng.randf_range(-66,75),rng.randf_range(-54,58))
			var h:=rng.randf_range(6.2,12.3)
			_box(_ground(p,h*0.5),Vector3(23,h+1,12.3),ASH)
			_roof(_ground(p,h+.25),25.1,13.2,3.2,BRICK.darkened(.3))
			if i%6==0:_box(_ground(p,h+3),Vector3(2,9.1,2.3),BURNT)
	_flush("Villages on the escarpment",false)
	for site:Vector2 in [Vector2(2097,-633),Vector2(1797,-398),Vector2(1563,-499),
			Vector2(1091,-421),Vector2(991,-189),Vector2(764,-154),Vector2(513,-287),
			Vector2(328,-215),Vector2(299,-56),Vector2(135,-56),Vector2(-34,-354)]:
		for i in 13:
			var p:=site+Vector2(rng.randf_range(-85,85),rng.randf_range(-46,46))
			var q:=_ground(p)
			var h:=rng.randf_range(.48,1.7)
			if i%3==0:
				_scar(q+up*0.19,rng.randf_range(1.4,3.5))
				continue
			if i%5==0:
				_box(q+up*0.48,Vector3(2.8,h*1.2,2.1),OCHRE)
				_roof(q+up*(0.3+h*.59),3.1,2.25,0.81,OCHRE.darkened(.18))
			for j in 4:
				var x:=Vector3.RIGHT.rotated(up,j*1.68+i)*h
				_beam(q+x*.18,q+x+up*h*.81,.21,Color("615537"))
	_flush("Field edges",false,550)

func _haze(atlas:Texture2D):
	var sites:=[
		[-697,-509,106],[-165,-327,150],[209,158,116],[302,406,201],[-169,-771,130],[-726,430,205]
	] if city else [
		[-1151,108,163],[-745,119,127],[-103,-400,131],[169,-300,86],[546,967,139],[1282,-920,112]]
	for row in sites:
		var p:=Vector2(row[0],row[1])
		if East.blocked("berlin" if city else "seelow",p):continue
		var height:float=row[2]
		var plume:=MeshInstance3D.new()
		var quad:=QuadMesh.new()
		quad.size=Vector2(height*0.62,height)
		plume.mesh=quad
		plume.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plume.position=_ground(p,height*0.49)
		plume.extra_cull_margin=height*0.6
		var smoke:=ShaderMaterial.new()
		smoke.shader=preload("res://east_smoke.gdshader")
		smoke.set_shader_parameter("grit",atlas)
		smoke.set_shader_parameter("seed",p.x*0.034)
		plume.material_override=smoke
		add_child(plume)

func _shelling():
	for anchor in [0,2,3,5,7]:
		_landmark(anchor)
		var dims:Vector2=East.CITY[anchor][1]
		for i in 2:
			var extent:float=dims.x if i==1 else dims.y
			for side:float in [-1.0,1.0]:
				var axis:=Vector3.RIGHT*side if i==0 else Vector3.BACK*side
				var across:=up.cross(axis)
				for j in ceili(extent*0.081):
					var off:=rng.randf_range(-0.44,0.44)*extent
					var p:=axis*(0.5*(dims.x if i==0 else dims.y)+1.1)+across*off
					_splinters(p,rng.randf_range(1.06,2.0))
					if anchor==2:continue
					var elev:=rng.randf_range(4.1,14.8)
					if anchor==0:
						var tower:=absf(off)>(46.0 if i==0 else 29.0)
						p+=axis*((0.5 if i==0 else -0.5) if tower else -1.0)
					elif anchor==3:p-=axis*(1.5 if i==0 else 1.0)
					elif anchor==5:
						if i==0 or absf(off)<25:continue
						p-=axis*0.5
					elif anchor==7:p-=axis*0.5
					p-=axis*1.055
					var mark:=p+up*elev
					for k in 9:
						var offset:=across*rng.randf_range(-1.4,1.4)+up*rng.randf_range(-1.25,1.25)
						var radius:=rng.randf_range(0.12,0.67)
						var x:=across*radius
						var y:=up*radius*rng.randf_range(0.71,1.24)
						var f:=mark+offset+axis*k*0.004
						_face(f-x,f-y,f+x,f+y,BURNT.darkened(rng.randf_range(0.05,0.47)))
		_flush("Rubble "+str(anchor),false,480)

# The Lehrter passenger platforms and the irregular west-bank freight sidings
# use different alignments. Unlike the tracked vehicles, rails are scenery.
func _sidings():
	for lane in Berlin.RAIL_BEDS:
		for j in range(1,lane.size()):
			var a:Vector2=lane[j-1]
			var b:Vector2=lane[j]
			var side:=a.direction_to(b).orthogonal()
			var n:=ceili(a.distance_to(b)/2.2)
			_beam(_ground(a),_ground(b),3.47,ASH,0.14)
			for sx:float in [-0.72,0.72]:
				var shift:=side*sx
				_beam(_ground(a+shift,0.21),_ground(b+shift,0.21),0.15,ZINC,0.15)
			for k in n:
				var v:=a.lerp(b,(k+0.5)/n)
				_beam(_ground(v-side*1.29,0.09),_ground(v+side*1.29,0.09),0.26,BURNT,0.16)
				if k%22!=9:continue
				var mast:=_ground(v+side*2.7)
				_beam(mast,mast+up*5.5,0.16,ZINC)
				var arm:=mast+up*5.08+Vector3(side.x,0.24,side.y)*1.31
				_beam(mast+up*5.08,arm,0.27,BRICK)
				_box(arm,Vector3(0.41,0.4,0.38),DARK)
	_flush("Goods tracks",false,1290)
	# The elevated city railway crossed above the north end of the terminal.
	# Leave breaks at bomb-damaged spans instead of complete floating track.
	for j in range(1,Berlin.VIADUCT.size()):
		var a:Vector2=Berlin.VIADUCT[j-1]
		var b:Vector2=Berlin.VIADUCT[j]
		var side:=a.direction_to(b).orthogonal()
		var spans:=ceili(a.distance_to(b)/20)
		for n in spans:
			var p:=a.lerp(b,float(n)/spans)
			var q:=a.lerp(b,(n+1.0)/spans)
			var gap:bool=(j*4+n)%17==4 and p.x> -150
			var lower:=East.physical_barrier("berlin",p)
			for s:float in [-1,1]:
				var shift:=side*(4.2*s)
				var base:=_ground(p+shift)
				var cap:=base+up*8.1
				var end:=_ground(q+shift,8.1)
				_beam(base,cap,0.52,ZINC)
				_beam(cap-up*2,_ground(p.lerp(q,0.16)+shift,7.83),0.31,ZINC)
				if gap:continue
				_beam(cap,end,0.74,BURNT,1.21)
				for rail:float in [1.72,3.18]:
					var off:=side*(rail*s)
					_beam(_ground(p+off,9.12),_ground(q+off,9.12),0.21,ZINC)
				if lower:
					var high:=cap+up*3.92
					_beam(high,end+up*3.92,0.42,ZINC)
					_beam(high,cap,0.42,ZINC)
					_beam(high,end,0.33,BURNT)
					_beam(cap,end+up*3.92,0.30,BURNT)
			if gap:continue
			_beam(_ground(p,8.73),_ground(q,8.73),9.16,ASH,0.55)
			_beam(_ground(p+side*4.5,7.6),_ground(p-side*4.5,7.6),1.07,BURNT,0.63)
	_flush("Stadtbahn",false)
	# Fragments of freight and platform furniture alongside the station.
	for parcel in [[-555,-614,-597,-624],[-420,-614,-363,-608],[-688,-390,-840,-333],
			[-519,-511,-484,-519],[-500,-604,-430,-609],[-351,-672,-336,-609]]:
		var p:=Vector2(parcel[0],parcel[1])
		var q:=Vector2(parcel[2],parcel[3])
		var axis:=p.direction_to(q)
		for i in ceili(p.distance_to(q)/6.0):
			var at:=p+axis*6.0*i
			if East.physical_barrier("berlin",at):continue
			var pose:=Basis(Vector3.UP,-axis.angle())
			var h:=rng.randf_range(0.43,1.04)
			var foot:=_ground(at)
			_box(foot+up*h*0.5,Vector3(1.73,h,1.03),OCHRE.darkened(0.31),pose)
			for side:float in [-1.0,1.0]:
				_box(foot+up*h*0.5+pose.x*side*0.48,Vector3(0.09,h+0.071,1.09),BURNT,pose)
			if i%3==0:_splinters(foot+pose.x*2.4,0.61)
	_flush("Station parcels",false,470)

func _debris():
	# Crumbled edges around the redesigned lanes. Keep the centre of each
	# road free of fake cover. All large walls and wrecks are damageable.
	for section in [[-603,-484,-619,-388],[-552,-594,-439,-594],[-457,-559,-388,-559],
			[-479,-456,-414,-473],[-647,-458,-808,-474],[-555,-374,-587,-360],
			[-405,-321,-361,-342],[-365,-259,-365,-294],[-318,-302,-269,-299],
			[-308,-211,-261,-218],[-266,-165,-274,-118],[-218,-252,-150,-258],
			[-176,-148,-100,-155],[-251,-49,-255,32],[-125,13,-137,46],
			[-115,67,-75,76],[53,218,121,198],[30,269,117,286]]:
		var p:=Vector2(section[0],section[1])
		var q:=Vector2(section[2],section[3])
		var side:=p.direction_to(q).orthogonal()
		var axis:=Basis(Vector3.UP,-(q-p).angle())
		var n:=maxi(6,ceili(p.distance_to(q)/3.8))
		for k in n:
			if k%5==2:continue
			var u:=p.lerp(q,k/float(n))+side*rng.randf_range(-2.2,2.2)
			if East.blocked("berlin",u):continue
			var h:=rng.randf_range(0.12,0.39)
			var bank:=_ground(u,-.06)
			var span:=rng.randf_range(1.2,3.85)
			var pose:=axis*Basis(Vector3.UP,rng.randf_range(-.52,.52))
			var tone:=BRICK.lerp(ASH,rng.randf_range(.37,.91)).darkened(.26)
			_chip(bank,pose.x*span*.53,pose.z*(.54+h),h*1.2,tone)
			for j in 8:
				var delta:=pose*Vector3(rng.randf_range(-.7,.7)*span,0,rng.randf_range(-1.,1.))
				var tilt:=Basis.from_euler(Vector3(.45*sin(j),j*1.64,.39*cos(j)))
				var width:=rng.randf_range(.2,.64)
				_box(bank+delta+up*.11,Vector3(width,.21,width*.61),tone.lightened(rng.randf_range(.0,.21)),tilt)
			if k%4==1:_splinters(_ground(u),rng.randf_range(0.47,0.93))
	_flush("Crumbled street edges",false,520)
	_court_debris()
	# Shattered trunks and old paths west of the open square. The Tiergarten
	# was a park scarred by artillery, never an extension of the tenement grid.
	for j in 5:
		var center:=Vector2(-772+float(j%3)*281,150+float(j/3)*246)
		for i in 95:
			var p:=center+Vector2(rng.randf_range(-187,147),rng.randf_range(-101,121))
			if absf(p.y-245+p.x*0.064)<21 or p.x> -110:continue
			var h:=rng.randf_range(0.65,2.7)
			var stem:=_ground(p)
			_beam(stem,stem+up*h,0.42,BURNT)
			var arm:=Vector3.RIGHT.rotated(up,rng.randf()*TAU)
			if i%4==0:_beam(stem+up*h*0.53,stem+up*(h+0.63)+arm,0.21,ASH)
			if i%2==0:
				var trunk:=stem+arm*rng.randf_range(4.1,8.6)
				_beam(stem+up*0.26,trunk+up*0.23,0.49,BURNT)
				_beam(trunk-arm*1.5,trunk+arm.rotated(up,1.3)*2+up*0.68,0.18,BURNT)
	_flush("Splintered wood",false,1170)
	for i in 4:
		# Low detail blackened tree line outside the play area.
		for j in 86:
			var v:=Vector2(-1560+i*350+rng.randf_range(-84,282),rng.randf_range(504,697))
			if v.x> -178:continue
			_tree(_ground(v),rng.randf_range(4.0,14.8))
		_flush("Old park "+str(i),false,1680)

func _chip(p:Vector3,x:Vector3,z:Vector3,h:float,c:Color):
	# Bottom vertices penetrate the actual ground. No horizontal decals or
	# coincident overlays remain at shallow angles through the gunsight.
	var peak:=p+up*h+x*0.12+z*0.37
	_face(p+x-z,p-x-z,peak,peak,c.darkened(.14))
	_face(p+x+z,p+x-z,peak,peak,c)
	_face(p-x+z,p+x+z,peak,peak,c.lightened(.04))
	_face(p-x-z,p-x+z,peak,peak,c)

func _court_debris():
	# Use the same frontage positions as the destructible scene. Bucket
	# nearby courts into small batches, so a gunner sees only local debris.
	var buckets:={}
	for site in East.fortifications("berlin"):
		if site[0] not in ["factory","ruin","archway","masonry","tenement"]:continue
		var cell:=Vector2i(floori(site[1].x/384),floori(site[1].y/384))
		if not buckets.has(cell):buckets[cell]=[]
		buckets[cell].append(site)
	for cell in buckets:
		for site in buckets[cell]:
			var axis:=Vector2.RIGHT.rotated(-site[2])
			var side:=axis.orthogonal()
			var half:Vector2=Berlin.SIZES[site[0]]*0.5
			var destroyed:bool=site[0] in ["ruin","factory"]
			for k:int in [-1,1]:
				if not destroyed and rng.randf()>0.42:continue
				var a:Vector2=site[1]+side*(half.y+rng.randf_range(0.9,1.8))*k
				a+=axis*half.x*rng.randf_range(-0.61,0.61)
				if site[0]=="archway":a+=axis*(4.2 if k>0 else -4.2)
				if East.physical_barrier("berlin",a):continue
				var span:float=2.55 if destroyed else 1.6
				var dim:float=0.83 if destroyed else 0.48
				var bank:=_ground(a,-0.06)
				var x:=Vector3(axis.x,0,axis.y)
				var z:=Vector3(side.x,0,side.y)
				_chip(bank,x*span,-z*dim,dim*.69,ASH.darkened(.46))
				for j in (8 if destroyed else 4):
					var p:=a+side*rng.randf_range(-1.28,1.27)+axis*rng.randf_range(-span,span)
					var dir:=x.rotated(up,rng.randf_range(-1.1,1.1))
					var size:=rng.randf_range(.13,dim)
					var tint:=BRICK.lerp(ASH,rng.randf_range(0.01,.99)).darkened(rng.randf_range(.28,.65))
					_chip(_ground(p,-0.06),dir*size,dir.cross(up)*size*.52,size*.85+.08,tint)
				if site[0]=="factory" and k==1:
					_beam(bank+x*1.1+up*.49,bank-x*1.91+up*.14,.21,BURNT)
		_flush("Brick spalls "+str(cell.x)+" "+str(cell.y),false,620)

# Coarse tree silhouettes persist in the overview. Keep the surviving
# foliage muted and discontinuous, with broken canopies in the inner park.
func _snag(p:Vector2,height:float,shadow:float):
	var o:=_ground(p,-0.18)
	var d:=Vector3(0.1,height,0.02)
	var v:=Vector3.RIGHT.rotated(up,rng.randf()*TAU)
	var u:=v.cross(up)
	var a:=o+d*.61
	var c:=BURNT.darkened(rng.randf_range(.15,.56))
	var r:=clampf(height*.031,.24,.52)
	_face(o-v*r,o+v*r,o+d+v*r*.37,o+d-v*r*.37,c)
	_face(o+u*r,o-u*r,o+d-u*r*.37,o+d+u*r*.37,c)
	_face(o+v*r,o-v*r,o+d-v*r*.37,o+d+v*r*.37,c)
	_face(o-u*r,o+u*r,o+d+u*r*.37,o+d-u*r*.37,c)
	for i in 3:
		var axis:=v.rotated(up,i*2.11)
		var bend:=a+axis*height*.22+up*height*.17
		var span:=axis.cross(up)*r*.61
		_face(a-span,a+span,bend,bend,c)
		_face(a+span,a-span,bend,bend,c)
		if shadow<0.08:continue
		var w:=height*shadow*rng.randf_range(.11,.23)
		var leaf:=Color("302c20").lerp(Color("514d33"),rng.randf_range(.0,.93))
		var top:=bend+up*w*1.52
		var left:=bend-axis*w
		var right:=bend+axis*w
		var z:=axis.cross(up)*w
		_face(right,left+z,top,top,leaf.darkened(.18))
		_face(left+z,left-z,top,top,leaf)
		_face(left-z,right,top,top,leaf.darkened(.42))
		_face(left-z,left+z,right,right,leaf.darkened(.5))
	# Dark patches of burned scrub at the tree line break up the bare ground.
	if height>7 and rng.randf()<.57:
		_chip(o,v*height*.41,u*height*.28,.81+height*.042,Color("383123"))

func _tiergarten():
	# The actual strip between west avenue and the government buildings.
	# Do not plant the Königsplatz, the cleared station approach or the river.
	for side:int in [-1,1]:
		for j in 58:
			var x:float=-1240+j*21.6
			var z:float=249-x*.065+side*21.6
			if rng.randf()<0.21:continue
			var p:=Vector2(x,z+rng.randf_range(-2.8,2.8))
			if x> -317 and x< -185:continue
			var h:=rng.randf_range(2.5,15.0)
			_snag(p,h,.72 if h>10.5 else 0.)
			if j%3==1:_beam(_ground(p),_ground(p+Vector2(7,4),.52),.43,BURNT)
	_flush("Charlottenburger Chaussee",false,2580)
	for i in 6:
		var x:float=-1370+213*i
		for k in 16:
			var p:=Vector2(x+rng.randf_range(-116,106),rng.randf_range(61,674))
			if p.x< -954 and p.y<185:continue
			if absf(p.y-249+p.x*.065)<37:continue
			if p.x> -470 and p.y<136:continue
			var width:=rng.randf_range(21,65)
			var along:=Vector2.RIGHT.rotated(rng.randf_range(-.71,.71))
			var depth:=along.orthogonal()
			for j in 19:
				var at:=p+along*rng.randf_range(-width,width)+depth*rng.randf_range(-24,24)
				if absf(at.y-249+at.x*.065)<18:continue
				if at.x> -346 and at.y<134:continue
				var tall:=rng.randf_range(3.8,16.8)
				var leaves:=rng.randf_range(.34,.92) if tall>9.0 else 0.0
				_snag(at,tall,leaves)
			# A low crescent of churned soil. Actual traverses with cover
			# and collision are the separately damageable trench features.
			for j in 6:
				var at:=p+along*width*((j-2.5)/3.0)+depth*absf(j-2.5)*3.8
				var yaw:=Vector3(along.x,0,along.y)
				_chip(_ground(at,-.17),yaw*width*.27,yaw.cross(up)*4.31,rng.randf_range(.57,1.36),Color("51412e"))
		_flush("Tiergarten reserve "+str(i),false,2670)
	# Fragments of former lawns and small copses east of the large enclosure.
	for j in 110:
		var p:=Vector2(rng.randf_range(-177,32),rng.randf_range(288,508))
		if absf(p.x+p.y*0.54)<19:continue
		_snag(p,rng.randf_range(4,14),rng.randf_range(0,.66))
	_flush("Torn canopy",false,2410)

func _station_forecourt():
	# Short fan of goods tracks and the embedded track of a damaged tramway.
	for line in [[-880,-319,-747,-362],[-805,-291,-708,-327],[-637,-413,-627,-483],
			[-538,-552,-570,-514],[-570,-514,-593,-478],[-593,-478,-579,-441],
			[-537,-551,-429,-560],[-429,-560,-347,-565]]:
		var p:=Vector2(line[0],line[1])
		var q:=Vector2(line[2],line[3])
		var side:=p.direction_to(q).orthogonal()
		for s:float in [-.725,.725]:
			_beam(_ground(p+side*s,.037),_ground(q+side*s,.037),.14,Color("302c2a"),.14)
	# Broken rails and cable standards. Wire pieces sag above road clearance.
	var run:=[Vector2(-411,-550),Vector2(-458,-548),Vector2(-498,-545),Vector2(-535,-539),
		Vector2(-559,-513),Vector2(-576,-486),Vector2(-570,-449)]
	for i in run.size():
		var q:Vector2=run[i]
		var p:=_ground(q)
		var top:=p+up*(6.3 if i!=4 else 4.1)
		_beam(p,top,.17,ZINC)
		_beam(p,p+up*1.5,.32,BURNT)
		_beam(top-Vector3(1.87,.19,.84),top+Vector3(1.87,.0,.84),.18,ZINC)
		if i==0 or i==4 or i==5:continue
		var previous:=_ground(run[i-1],6.3)
		var middle:=top.lerp(previous,.54)-up*.76
		_beam(top,middle,.055,DARK)
		_beam(middle,previous,.055,DARK)
	_flush("Station street furniture",false,725)
