extends Node3D
## Render-only aircraft impact effects. Time and random state are independent
## of the engine clock and gameplay RNG. All pieces use the same simulation space as vessels.

enum { PANEL, CHIP, SPARK, SPRAY, FIRE, RING }
const BUDGET := [28, 124, 192, 224, 124, 12]
const SITE_LIMIT := 7
const MAX_AGE := 10.5
const STEEL := [Color("475358"), Color("8d9693"), Color("262d32"), Color("5e695f")]
const SEA := Color("d7f4ff")
const SCARLET := Color("ef4810")
const YELLOW := Color("ffbe43")
const CORE := Color("fff0a6")
static var _meshes: Array[Mesh] = []
var _batches: Array[MultiMesh] = []
var _counts := PackedInt32Array()
var _rng := RandomNumberGenerator.new()
var _lamp: OmniLight3D
var _sites: Array[Site] = []
var _fires: Array[Site] = []

class Site:
	var vessel
	var anchor := Vector3.ZERO
	var point := Vector3.ZERO
	var course := Vector3.FORWARD
	var size := 1.0
	var player := false
	var naval := false
	var age := 0.0
	var fire_timer := 0.0
	var smoke_timer := 0.0
	var pieces: Array[Piece] = []

class Piece:
	var kind: int
	var pos: Vector3
	var v: Vector3
	var color: Color
	var dims: Vector3
	var orientation := Basis.IDENTITY
	var axis := Vector3.UP
	var spin := 0.0
	var life: float
	var age := 0.0
	var phase := 0.0
	var floating := false
	var parked := false
	var bounced := false

func _ready() -> void:
	_rng.seed = 272714
	if _meshes.is_empty():
		_meshes.assign([_skin(true),_skin(false),_streak(true),_streak(false),_flame(),_ring()])
	_counts.resize(BUDGET.size())
	for i in BUDGET.size():
		var node := MultiMeshInstance3D.new()
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = _meshes[i]
		batch.instance_count = BUDGET[i]
		batch.visible_instance_count = 0
		node.multimesh = batch
		if i>=SPARK: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_batches.append(batch)
	_lamp = OmniLight3D.new()
	_lamp.light_color = Color("ff962f")
	_lamp.shadow_enabled = false
	_lamp.visible = false
	add_child(_lamp)

func _paint(lit:bool, translucent:bool) -> StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.cull_mode=BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo=true
	m.vertex_color_is_srgb=true
	if not lit:
		m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.roughness=0.58
		m.metallic=0.28
	if translucent:
		m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		m.depth_draw_mode=BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m

func _tri(st:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,tint:Color):
	st.set_color(tint)
	st.set_normal((b-a).cross(c-a).normalized())
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

func _skin(panel:bool) -> ArrayMesh:
	# Folded sheet metal, exposed ribs and a painted identification stripe.
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_paint(true,false))
	var stations := [-0.50,-0.33,0.03,0.21,0.26,0.50]
	var ribs := [0.57,0.49,0.45,0.4,0.39,0.31]
	for i in 5:
		var x:float=stations[i]
		var y:float=stations[i+1]
		var a:=Vector3(x,0.036,-ribs[i])
		var b:=Vector3(y,0.036,-ribs[i+1])
		var c:=Vector3(x,0.0,ribs[i])
		var d:=Vector3(y,0.0,ribs[i+1])
		if i==0:
			a.x+=0.105
			c.y=-0.24
		if i==4: d.y=0.14
		var m:=Vector3(x,0.11,-0.09)
		var n:=Vector3(y,0.11,-0.09)
		var tint:=Color("3c5c78") if panel else Color("d6d9d3")
		if i==3: tint=Color("e7dec2") if panel else Color("727975")
		_tri(st,a,m,b,tint)
		_tri(st,m,n,b,tint)
		_tri(st,m,c,n,tint.darkened(0.12))
		_tri(st,c,d,n,tint.darkened(0.12))
		_tri(st,b,c,a,Color("7a817b"))
		_tri(st,d,c,b,Color("7a817b"))
		_tri(st,a,c,m,Color("303841"))
		if i==4: _tri(st,n,d,b,Color("434948"))
	return st.commit()

func _streak(hot:bool) -> ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m:=_paint(false,true)
	if hot:
		m.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
		m.render_priority=3
	st.set_material(m)
	for i in 4:
		var a:=Vector3.RIGHT.rotated(Vector3.UP,i*PI/2)*0.5
		var b:=a.rotated(Vector3.UP,PI/2)
		st.set_normal((a+b).normalized())
		st.set_color(Color(1,1,1,0))
		st.add_vertex(Vector3.DOWN*0.84)
		st.set_color(Color.WHITE)
		st.add_vertex(a)
		st.add_vertex(b)
		_tri(st,a,Vector3.UP*0.16,b,Color.WHITE)
	return st.commit()

func _flame() -> QuadMesh:
	var image:=Image.create(64,64,false,Image.FORMAT_RGBA8)
	var noise:=FastNoiseLite.new()
	noise.seed=5927
	noise.frequency=0.125
	for y in 64:
		for x in 64:
			var q:=(Vector2(x,y)-Vector2(31.5,35.0))/32.0
			var n:=noise.get_noise_2d(x,y)+0.47*noise.get_noise_2d(x*3.42,y*3.42)
			q.y+=0.18*n
			q.x=q.x*(1.0+maxf(-q.y,0.0)*0.66)+0.2*n
			var t:=clampf(1.0-q.length()+0.24*n,0.0,1.0)
			var border:=smoothstep(0.0,7.0,minf(mini(x,63-x),mini(y,63-y)))
			image.set_pixel(x,y,Color(0.72+0.58*t,0.15+1.04*t,0.08+0.95*t*t,border*smoothstep(0.0,0.52,t)))
	image.generate_mipmaps()
	var mat:=_paint(false,true)
	mat.albedo_texture=ImageTexture.create_from_image(image)
	mat.billboard_mode=BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale=true
	mat.render_priority=1
	var quad:=QuadMesh.new()
	quad.size=Vector2.ONE
	quad.material=mat
	return quad

func _ring() -> ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_paint(false,true))
	for i in 89:
		var a:=TAU*i/88.0
		var out:=Vector3(sin(a),0,cos(a))
		var r:=1.0+0.021*sin(7*a)+0.027*cos(13*a)
		var width:=0.13+0.044*cos(23*a)
		for j in 3:
			st.set_color(Color(1,1,1,0.81+0.17*sin(15*a) if j==1 else 0.0))
			st.add_vertex(out*(r+(j-1)*width)+Vector3.UP*0.09*sin(9*a))
		if i>0:
			var k:=(i-1)*3
			for idx in [0,3,1,1,3,4,1,4,2,2,4,5]: st.add_index(k+idx)
	return st.commit()

func _radial() -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP,_rng.randf_range(0,TAU))

func _piece(s:Site,kind:int,pos:Vector3,v:Vector3,dims:Vector3,color:Color,life:float) -> Piece:
	var p:=Piece.new()
	p.kind=kind
	p.pos=pos
	p.v=v
	p.dims=dims
	p.color=color
	p.life=life
	p.phase=_rng.randf()*TAU
	s.pieces.append(p)
	return p

func impact(point:Vector3,velocity:Vector3,ship,large:bool,fx) -> void:
	if _sites.size()>=SITE_LIMIT:
		for i in _sites.size():
			if not _sites[i].player:
				_sites.remove_at(i)
				break
		if _sites.size()>=SITE_LIMIT: _sites.pop_back()
	var s:=Site.new()
	s.player=large
	if large: _sites.push_front(s)
	else: _sites.append(s)
	s.vessel=ship
	s.point=point
	var flat:=Vector3(velocity.x,0,velocity.z)
	if flat.length_squared()>0.01: s.course=flat.normalized()
	s.size=(1.0 if large else 0.64)*clampf(0.7+velocity.length()*0.0035,0.82,1.28)
	var scale_:float=s.size
	if ship!=null:
		s.anchor=ship.model.transform.affine_inverse()*point
		fx.deck_blast(point,ship.vel,scale_)
		for i in (21 if large else 12):
			var ray:=_radial()
			var p:=point+(ray*_rng.randf_range(0.25,3.1)+Vector3.UP*_rng.randf_range(1.4,2.9))*scale_
			var rise:Vector3=ray*_rng.randf_range(2.5,7.1)+Vector3.UP*_rng.randf_range(3.8,10.7)+ship.vel
			_piece(s,FIRE,p,rise,Vector3(6,7.6,1)*scale_*_rng.randf_range(0.67,1.22),CORE,_rng.randf_range(0.64,1.49))
		for i in (69 if large else 28):
			_spark(s,point,flat*0.15+ship.vel,24.0)
	else:
		s.point.y=0.46
		fx.water_impact(s.point,s.course,scale_)
		for i in (94 if large else 41):
			var out:=_radial()
			var spread:=_rng.randf_range(0.13,1)
			var speed:=_rng.randf_range(13,21)*sqrt(scale_)
			var v:=out*speed*spread+Vector3.UP*speed*(1.22-0.79*spread)+flat*0.074
			var size:=_rng.randf_range(0.042,0.205)*scale_
			_piece(s,SPRAY,s.point+out*spread,v,Vector3(size,size*7.9,size),SEA,4.4)
		for i in 3:
			var radius:float=(8.4+i*5.6)*scale_
			var wave:=_piece(s,RING,s.point+s.course*i*1.6,s.course*0.55,Vector3(radius,1.0,radius*1.14),SEA,4.65+i*0.49)
			wave.age=-0.26*i
			wave.orientation=Basis.looking_at(s.course,Vector3.UP)
	for i in (28 if large else 15):
		var panel:=i<3
		var out:=_radial()
		var dims:=Vector3(3.4,2.5,1.54) if panel else Vector3(1.4,0.83,0.55)
		dims*=_rng.randf_range(0.44,1.2)*scale_
		var offset:=out*_rng.randf_range(0.7,2.2)+Vector3.UP*0.72
		var thrust:=flat*_rng.randf_range(0.055,0.20)+out*_rng.randf_range(3.6,18.0)
		thrust.y=_rng.randf_range(3.8,15.5)
		var piece:=_piece(s,PANEL if panel else CHIP,s.point+offset,thrust,dims,Color.WHITE if panel else STEEL[i%4],_rng.randf_range(6.5,10.3))
		piece.axis=(out+Vector3.UP*_rng.randf_range(-1,1)).normalized()
		piece.orientation=Basis(Vector3.UP,piece.phase)
		piece.spin=_rng.randf_range(1.6,6.5)*(1 if panel else 2)

func _spark(s:Site,point:Vector3,inherited:Vector3,power:float):
	var scatter:=_radial()*_rng.randf_range(0.1,1.1)+Vector3.UP*_rng.randf_range(0.25,1.2)
	var v:=inherited+scatter*power*s.size
	var size:=_rng.randf_range(0.037,0.103)*s.size
	_piece(s,SPARK,point,v,Vector3(size,size*12,size),CORE,_rng.randf_range(0.58,1.62))

# Weapon hits have their own bounded pool. Repeated hits in the same
# compartment feed one fire without displacing a player's crash sequence.
func naval_hit(ship,local:Vector3,part:String,weapon:String,lost:Array,fx):
	var hull:Transform3D=ship.model.transform
	var contact:=hull*local
	var charge:=weapon=="torpedo"
	var cooking_off:bool="magazine" in lost
	var size:=0.58 if weapon=="rocket" else (1.32 if weapon=="bomb" else 0.93)
	if cooking_off: size=1.54
	var seat:=local
	seat.x=clampf(local.x,-ship.beam*0.41,ship.beam*0.41)
	seat.y=ship.height
	if part=="bridge":seat.y=clampf(local.y,ship.height,ship.height+5.2)
	if part in ["aa","guns"]:seat.y=maxf(ship.height,local.y-1.0)
	var s:Site
	for site in _fires:
		if site.vessel==ship and site.anchor.distance_to(seat)<6.0:
			s=site
			break
	if s==null:
		if _fires.size()>=12: _fires.pop_front()
		s=Site.new()
		s.naval=true
		s.size=0
		s.vessel=ship
		_fires.append(s)
	s.anchor=seat
	s.point=hull*seat
	s.age=0.0
	s.size=maxf(s.size,clampf(size,0.62,1.48))
	var vent:=s.point if cooking_off else contact
	var out:Vector3=ship.course.x*signf(local.x)
	if charge:
		fx.torpedo_plume(contact,out)
		for i in 54:
			var dir:=out.rotated(Vector3.UP,_rng.randf_range(-1.53,1.53))
			var v:=dir*_rng.randf_range(3.1,16.0)+Vector3.UP*_rng.randf_range(8.4,25.0)
			_piece(s,SPRAY,Vector3(contact.x,0.52,contact.z),v,Vector3(0.19,2.1,0.19),SEA,3.3)
		vent=s.point
	elif contact.y<2.35: fx.splash(contact,2.6)
	if not charge or cooking_off:
		fx.deck_blast(vent,ship.vel,size)
		for i in (16 if size>1.0 else 8):
			var ray:=_radial()
			var p:=vent+(ray*_rng.randf_range(0.2,2.2)+Vector3.UP*1.35)*size
			var v:Vector3=ship.vel+ray*_rng.randf_range(3.0,7.5)+Vector3.UP*_rng.randf_range(3.8,10.7)
			_piece(s,FIRE,p,v,Vector3(5.2,6.8,1)*size*_rng.randf_range(0.7,1.3),CORE,_rng.randf_range(0.52,1.38))
	for i in (40 if size>1.0 else 16):
		_spark(s,vent,ship.vel+out*2.2,21.0)
	for i in (14 if size>1.0 else 6):
		var dir:=_radial()
		var v:Vector3=ship.vel+dir*_rng.randf_range(4,16)+Vector3.UP*_rng.randf_range(5,18)
		var piece:=_piece(s,CHIP,vent+Vector3.UP*0.8,v,Vector3(1.6,1.0,0.7)*_rng.randf_range(0.45,1.2),STEEL[i%4],_rng.randf_range(5.0,9.5))
		piece.axis=dir
		piece.spin=_rng.randf_range(3.0,8.0)

func burning_on(ship) -> bool:
	for s in _fires:
		if s.vessel==ship and s.point.y>0.15: return true
	for s in _sites:
		if s.vessel==ship and s.point.y>0.15 and s.age<(6.0 if s.player else 4.0):
			return true
	return false

func _burn(s:Site,d:float,fx):
	if s.vessel.gone or not is_instance_valid(s.vessel.model): return
	var point:Vector3=s.vessel.model.transform*s.anchor
	s.point=point
	if point.y<0.15: return
	var heat:=1.0-smoothstep(2.0,8.8 if s.player else 5.4,s.age)
	if s.naval: heat=smoothstep(0.04,0.52,s.vessel.fire)*smoothstep(0.15,1.45,point.y)
	if heat<0.01: return
	var speed:Vector3=s.vessel.vel
	s.fire_timer-=d
	s.smoke_timer-=d
	if s.fire_timer<=0:
		s.fire_timer=0.051 if s.player or s.naval else 0.12
		var jet:=point+(_radial()*_rng.randf_range(0.0,3.25)+Vector3.UP*0.89)*s.size
		var drift:=speed*0.63+Vector3(1.5,_rng.randf_range(3.9,6.0),0.23)
		_piece(s,FIRE,jet,drift,Vector3(3.8,6.0,1)*s.size*sqrt(heat)*_rng.randf_range(0.64,1.31),CORE.lerp(YELLOW,0.32),_rng.randf_range(0.58,1.25))
		_spark(s,jet,speed*0.57,8.5)
	if s.smoke_timer<=0:
		s.smoke_timer=0.12 if s.player or s.naval else 0.23
		fx.deck_smoke(point+_radial()*1.84,speed,s.size*(2.4+heat*3.7))
	var intensity:=s.size*heat*(2.3+sin(s.age*20)*0.41+4.3*exp(-3*s.age))
	if intensity>_lamp.light_energy:
		_lamp.visible=true
		_lamp.position=point+Vector3.UP*2.5
		_lamp.omni_range=s.size*(13.0+heat*8.0)
		_lamp.light_energy=intensity

func _put(k:int,at:Vector3,frame:Basis,dims:Vector3,c:Color):
	var index:=_counts[k]
	if index>=BUDGET[k]: return
	frame.x*=dims.x
	frame.y*=dims.y
	frame.z*=dims.z
	_batches[k].set_instance_transform(index,Transform3D(frame,at))
	_batches[k].set_instance_color(index,c)
	_counts[k]+=1

func _metal(s:Site,p:Piece,d:float,fx):
	var ship=s.vessel
	var ship_ok:bool=ship!=null and not ship.gone and is_instance_valid(ship.model)
	var world:Transform3D=ship.model.transform if ship_ok else Transform3D.IDENTITY
	var at:=p.pos
	var frame:=p.orientation
	if p.parked:
		if not ship_ok:
			p.age=p.life
			return
		at=world*p.pos
		frame=world.basis*frame
	elif p.floating:
		p.v*=exp(-1.6*d)
		p.pos+=p.v*d
		var wave:=p.age*3.4+p.phase
		p.pos.y=0.36+sin(wave)*0.19
		at=p.pos
		frame=Basis(Vector3.UP,p.phase+0.13*p.age)*Basis(Vector3.RIGHT,0.19*sin(wave))
	else:
		var old:=p.pos
		p.v.y-=9.81*d
		p.v*=exp(-0.32*d)
		p.pos+=p.v*d
		p.orientation=Basis(p.axis,p.spin*d)*p.orientation
		at=p.pos
		frame=p.orientation
		if ship_ok:
			var local:Vector3=world.affine_inverse()*p.pos
			var height:float=ship.height+0.13
			if local.y<=height and (world.affine_inverse()*old).y>=height-0.05 and absf(local.x)<ship.beam*0.49 and absf(local.z)<ship.length*0.48:
				local.y=height
				p.pos=world*local
				at=p.pos
				if not p.bounced and p.v.y<-4:
					p.bounced=true
					p.v=ship.vel+(p.v-ship.vel).bounce(world.basis.y)*0.32
					p.spin*=0.52
				else:
					p.parked=true
					p.pos=local
					p.orientation=Basis(Vector3.UP,p.phase)
					frame=world.basis*p.orientation
		if not p.parked and p.pos.y<=0.32:
			p.floating=true
			p.v=Vector3(p.v.x,0,p.v.z)*0.16
			if p.kind==PANEL: fx.splash(p.pos,1.25)
			else: fx.foam(p.pos,0.26)
	var fade:=1.0-smoothstep(0.82,1.0,p.age/p.life)
	_put(p.kind,at,frame,p.dims*fade,p.color)

func _animate(s:Site,p:Piece,d:float,fx):
	var u:=p.age/p.life
	match p.kind:
		PANEL,CHIP: _metal(s,p,d,fx)
		FIRE:
			if s.naval and s.point.y<0.15:
				p.age=p.life
				return
			p.pos+=p.v*d
			var size:float=0.5+0.75*sin(PI*u)
			var color:=p.color.lerp(SCARLET,smoothstep(0.12,0.94,u))
			color.a=1.0-smoothstep(0.4,1,u)
			# Keep the soft lower edge of the flame above the steel. Cutting
			# a billboard through the deck leaves a ruler-straight orange seam.
			var centre:=p.pos
			centre.y=maxf(centre.y,s.point.y+p.dims.y*size*0.40)
			_put(FIRE,centre,Basis.IDENTITY,p.dims*size,color)
		RING:
			p.pos+=p.v*d
			var r:=0.12+sqrt(u)*1.38
			var c:=p.color
			c.a=0.89*(1.0-smoothstep(0.15,1.0,u))
			_put(RING,p.pos,p.orientation,p.dims*Vector3(r,1,r),c)
		SPRAY,SPARK:
			p.v.y-=9.81*d
			p.v*=exp((-1.15 if p.kind==SPARK else -0.36)*d)
			p.pos+=p.v*d
			if p.pos.y<0.18:
				p.age=p.life
				return
			var axis:=p.v.normalized()
			var x:=axis.cross(Vector3.UP if absf(axis.y)<0.97 else Vector3.RIGHT).normalized()
			var frame:=Basis(x,axis,x.cross(axis))
			var c:=CORE.lerp(SCARLET,u) if p.kind==SPARK else SEA
			c.a=1.0-smoothstep(0.36,1.0,u)
			var stretch:=clampf(p.v.length()/18.0,0.2,1.8)
			_put(p.kind,p.pos,frame,p.dims*Vector3(1,stretch,1),c)

func step(d:float,fx) -> void:
	if _sites.is_empty() and _fires.is_empty(): return
	_lamp.light_energy=0.0
	_lamp.visible=false
	_counts.fill(0)
	for s in _sites + _fires:
		s.age+=d
		if s.vessel!=null: _burn(s,d,fx)
		for i in range(s.pieces.size()-1,-1,-1):
			var p:=s.pieces[i]
			p.age+=d
			if p.age>=p.life:
				s.pieces.remove_at(i)
			elif p.age>=0:
				_animate(s,p,d,fx)
	for i in range(_sites.size()-1,-1,-1):
		var s:=_sites[i]
		if s.age>=MAX_AGE or (s.pieces.is_empty() and s.age>8.8):
			_sites.remove_at(i)
	for i in range(_fires.size()-1,-1,-1):
		var site:=_fires[i]
		if site.pieces.is_empty() and (site.vessel.gone or site.vessel.fire<=0.04 or site.point.y<0.15):
			_fires.remove_at(i)
	for i in _batches.size(): _batches[i].visible_instance_count=_counts[i]

func active_count() -> int:
	return _sites.size()
