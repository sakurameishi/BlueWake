extends RefCounted
## A separate, metrically aligned footprint for each monument. It is shared
## by the facade cutout shader, direct fire, blast damage and route checks.
const East=preload("res://east_layout.gd")
const PARENTS:=[0,0,2,3,4,4,6,7]
const LABELS:=["国会大厦","国会大厦","克罗尔歌剧院","内政部","莱尔特车站","莱尔特车站","勃兰登堡门","瑞士使馆"]
const TILE:=10.0
const GRID:=36
const PAD:=GRID/2
const UP:=Vector3.UP
var f
var blocks:={}
var falling:=[]
var stones:=[]
var _piles:=[]
var _dust:=RandomNumberGenerator.new()
var _touched:=false
var destroyed:=0

func _init(forts):
	f=forts
	_dust.seed=19450430

func prepare():
	for idx in East.CITY.size():
		var k:int=PARENTS[idx]
		var s:Dictionary=f.sites[idx]
		s.label=LABELS[idx]
		s.block=k
		stones.append(s)
		if not blocks.has(k):
			var local:Transform3D=s.frame
			local.origin-=f.terrain.position
			blocks[k]={"id":k,"inv":s.inv,"frame":s.frame,"local":local,"sites":[],"draw":[],"cells":{},
				"fall":-1.0,"lost":0,"pulses":0,"damage":0.0,"limit":0.0}
		var b:Dictionary=blocks[k]
		b.sites.append(idx)
		var extent:AABB=b.inv*s.frame*s.parts[0].bounds
		s.local=extent
		var a:=_key(extent.position+Vector3.ONE*.001)
		var z:=_key(extent.end-Vector3.ONE*.001)
		for x in range(a.x,z.x+1):
			for y in range(a.y,z.y+1):
				var key:=Vector2i(x,y)
				var box:=AABB(Vector3((x-PAD)*TILE,-1,(y-PAD)*TILE),Vector3(TILE,60,TILE)).intersection(extent)
				if box.get_volume()<=0:continue
				if b.cells.has(key):
					b.cells[key].bounds=b.cells[key].bounds.merge(box)
				else:
					b.cells[key]={"id":x+y*GRID,"key":key,"label":"承重区","role":"stone","dead":false,"hp":1.86,"max_hp":1.86,"bounds":box}
	var scene=f.terrain.get_node("Spreebogen")
	for child in scene.get_children():
		if child.has_meta("berlin_id"):
			var id:int=child.get_meta("berlin_id")
			blocks[PARENTS[id]].draw.append(child)
	for b:Dictionary in blocks.values():
		# A heavy explosive may remove several columns. A single bomb cannot
		# collapse an undamaged landmark. Concentrated hits undermine neighbours.
		b.limit=clampf(sqrt(float(b.cells.size()))*.91,4.5,13.0)

func _key(v:Vector3)->Vector2i:
	return Vector2i(floori(v.x/TILE)+PAD,floori(v.z/TILE)+PAD)

func _cut(b:Dictionary,p:Vector3)->bool:
	var cell=b.cells.get(_key(p))
	return cell!=null and cell.dead

func obstructs(s:Dictionary,p:Vector3,pad:float)->bool:
	if s.dead:return false
	var b:Dictionary=blocks[s.block]
	var q:Vector3=b.inv*p
	if not s.local.grow(pad).has_point(q):return false
	return b.lost==0 or not _cut(b,q.clamp(s.local.position+Vector3.ONE*.01,s.local.end-Vector3.ONE*.01))

func blocked(p:Vector3)->bool:
	for s in stones:
		if s.dead or absf(s.pos.x-p.x)>145 or absf(s.pos.z-p.z)>145:continue
		if obstructs(s,p,1.3):return true
	return false

func speed(p:Vector3)->float:
	if not _touched:return 1.0
	for s in stones:
		if absf(s.pos.x-p.x)>145 or absf(s.pos.z-p.z)>145:continue
		var b:Dictionary=blocks[s.block]
		if b.lost==0:continue
		var q:Vector3=b.inv*p
		if s.local.grow(1.1).has_point(Vector3(q.x,0,q.z)) and (s.dead or _cut(b,q)):return 0.41
	return 1.0

func raycast(s:Dictionary,a:Vector3,end:Vector3,pad:float)->Array:
	if s.dead:return []
	var b:Dictionary=blocks[s.block]
	var x:Vector3=b.inv*(s.frame*a)
	var y:Vector3=b.inv*(s.frame*end)
	var box:AABB=s.local
	var first=box.grow(pad).intersects_segment(x,y)
	if first==null:return []
	var dir:=y-x
	var norm:=maxf(.000001,dir.length_squared())
	var entry:float=clampf((first-x).dot(dir)/norm,0.,1.)
	var p:Vector3=first+dir.normalized()*.002
	var key:=_key(p.clamp(box.position+Vector3.ONE*.01,box.end-Vector3.ONE*.01))
	var c=b.cells.get(key)
	if c!=null and not c.dead:return [entry,c]
	# The enclosing box may now contain several breaches. Walk only the
	# intersected grid strip, stopping at a surviving pier behind a hole.
	var step:=Vector2i(signi(int(dir.x*1000)),signi(int(dir.z*1000)))
	var dx:=TILE/absf(dir.x) if step.x!=0 else INF
	var dz:=TILE/absf(dir.z) if step.y!=0 else INF
	var tx:=((key.x-PAD+int(step.x>0))*TILE-x.x)/dir.x if step.x!=0 else INF
	var tz:=((key.y-PAD+int(step.y>0))*TILE-x.z)/dir.z if step.y!=0 else INF
	for i in GRID*2:
		if minf(tx,tz)>1.0:break
		if tx<tz:
			entry=tx
			tx+=dx
			key.x+=step.x
		else:
			entry=tz
			tz+=dz
			key.y+=step.y
		if not box.grow(pad+.005).has_point(x+dir*entry):break
		c=b.cells.get(key)
		if c!=null and not c.dead:return [entry,c]
	return []

func _update(b:Dictionary):
	if not b.has("atlas"):
		var image:=Image.create_empty(GRID,GRID,false,Image.FORMAT_R8)
		b.atlas=image
		b.texture=ImageTexture.create_from_image(image)
		for node in b.draw:
			var mat:=ShaderMaterial.new()
			mat.shader=preload("res://east_stone.gdshader")
			mat.set_shader_parameter("grit",f.terrain._earth.get_shader_parameter("grain"))
			mat.set_shader_parameter("footprint",b.local.affine_inverse())
			mat.set_shader_parameter("scar_map",b.texture)
			mat.set_shader_parameter("fractured",true)
			node.material_override=mat
	for cell in b.cells.values():
		var scar:=1.0 if cell.dead else clampf(0.73*(1.-cell.hp/cell.max_hp),0.,.74)
		b.atlas.set_pixelv(cell.key,Color(scar,0,0))
	b.texture.update(b.atlas)

func damage(s:Dictionary,p:Vector3,r:float,strength:float,direct:Dictionary)->int:
	var b:Dictionary=blocks[s.block]
	if b.fall>=0 or strength<.24:return 0
	var q:Vector3=b.inv*p
	# The station and parliament have adjoining volumes. Apply each blast once.
	if b.sites.size()>1 and s.id!=b.sites[0]:
		var other:Dictionary=stones[b.sites[0]]
		if other.bounds.grow(r).has_point(p):return 0
	var destroyed_now:=0
	var changed:=false
	for cell:Dictionary in b.cells.values():
		if cell.dead:continue
		var a:AABB=cell.bounds
		var dist:=q.distance_to(q.clamp(a.position,a.end))
		var struck:bool=cell.id==direct.get("id",-1)
		if not struck and dist>=r:continue
		var amount:=strength*(1.35 if struck else pow(1.0-dist/r,1.45))
		if amount<.11:continue
		cell.hp-=amount
		b.damage+=minf(amount,1.86)
		changed=true
		if cell.hp>0:continue
		b.lost+=1
		cell.hp=0.0
		cell.dead=true
		_touched=true
		_pile(b,cell,true)
		if destroyed_now<2:
			f._scatter(b.frame*cell.bounds.get_center(),p,s,cell,1.25)
		destroyed_now+=1
	if changed:_update(b)
	if b.lost>=maxf(2.,ceilf(b.limit*.52)) and b.lost+b.damage*.10>=b.limit:
		b.fall=0.0
		b.lean=Vector3(q.z,0,-q.x).normalized()
		if b.lean.is_zero_approx():b.lean=Vector3.FORWARD
		falling.append(s.block)
		if f.g!=null and f.g.get("sound")!=null:f.g.sound.at("boom",p,1.1)
		if f.g!=null and f.g.get("ops")!=null:f.g.ops.radio("前线  /  "+s.label+"正在坍塌，注意瓦砾。")
	return destroyed_now

func _make_heaps():
	# Six reusable piles. Twisted beams, broken bricks and a sloping core
	# occupy the former footprint. Lower layers can be crawled over.
	for i in 6:
		f._rubble=true
		f._chips.seed=194507+i
		var tone:Color=[Color("5a4d42"),Color("5e5147"),Color("514c45")][i%3]
		# A dark, buried scree apron seats the pile on crater lips. Broken
		# cross walls and sections of colonnade project above the rubble.
		f._stub(Vector3(0,-.92,0),Vector3(1.21,1.32,1.15),tone.darkened(.23))
		if i in [0,3]:
			for k in 4:
				var offset:=Vector3(-.30+.19*k,.02,-.18+.041*k)
				f._stub(offset,Vector3(.20,_dust.randf_range(.72,1.87),.11),tone.lightened(.08))
		elif i==2:
			for j in 3:
				f._rod(Vector3(-.31,.16,j*.14-.22),Vector3(.29,.71,.04+.12*j),.046,Color("948572"),7,false)
		for j in 5:
			var p:=Vector3(_dust.randf_range(-.28,.28),-.05,_dust.randf_range(-.28,.28))
			f._stub(p,Vector3(.44,_dust.randf_range(.3,1.05),.4),tone)
		for j in 19:
			var v:=Vector3(_dust.randf_range(-.48,.48),0,_dust.randf_range(-.48,.48))
			v.y=maxf(.03,.48-.76*v.length())
			var turn:=Basis.from_euler(Vector3(_dust.randf_range(-.24,.24),_dust.randf_range(-.5,.5),_dust.randf_range(-.41,.41)))
			f._box(v,Vector3(_dust.randf_range(.09,.31),.23,.17),tone.darkened(_dust.randf_range(0,.29)),turn,false)
		for j in 4:
			var y:=_dust.randf_range(.16,.52)
			f._beam(Vector3(-.4,y,-.3+j*.2),Vector3(.34,y*1.68,.2-j*.09),.03,Color("433831"))
		_piles.append(f._assemble([{"dead":false,"hp":1.,"max_hp":1.,"geometry":f._take_geometry()}]))
		f._rubble=false

func _pile(b:Dictionary,cell:Dictionary,opening:bool):
	if _piles.is_empty():_make_heaps()
	var a:AABB=cell.bounds
	var p:Vector3=b.frame*a.get_center()
	p.y=f.terrain.height_at(p)
	var h:=_dust.randf_range(.48,1.12) if opening else _dust.randf_range(1.2,3.8)
	var size:=Vector3(a.size.x*1.02,h,a.size.z*1.02)
	var ground:=p.y
	for x in [-.32,.32]:
		for z in [-.32,.32]:
			ground=minf(ground,f.terrain.height_at(p+b.frame.basis*Vector3(size.x*x,0,size.z*z)))
	p.y=lerpf(p.y,ground,.54)
	# Avoid mirrored geometry for the oblique partial cells at a corner.
	if size.x<.1 or size.z<.1:return
	var xf:=Transform3D(b.frame.basis*Basis(UP,_dust.randf_range(-.34,.34))*Basis.from_scale(size),p)
	var ix:=_dust.randi_range(0,5)
	if not b.has("batches"):b.batches={}
	if not b.batches.has(ix) or b.batches[ix].visible_instance_count==b.batches[ix].instance_count:
		var node:=MultiMeshInstance3D.new()
		var batch:=MultiMesh.new()
		batch.transform_format=MultiMesh.TRANSFORM_3D
		batch.mesh=_piles[ix]
		batch.instance_count=48
		batch.visible_instance_count=0
		node.multimesh=batch
		f.add_child(node)
		b.batches[ix]=batch
	var mesh:MultiMesh=b.batches[ix]
	mesh.set_instance_transform(mesh.visible_instance_count,xf)
	mesh.visible_instance_count+=1
	cell.pile=mesh
	cell.slot=mesh.visible_instance_count-1
	cell.anchor=p
	if opening or cell.id%13==0:
		f._ignite(p,b.sites[0],2.3,22)
		if f.g!=null and f.g.get("fx")!=null:f.g.fx.smoke(p,4.8,false)
	if h>1.95:
		# Only the taller rubble blocks the tracks and low shots. It can
		# itself be cleared with a further direct hit.
		var w:=Vector3(size.x*.57,h*.61,size.z*.57)
		var box:=AABB(-w*.5,w)
		var frame:=Transform3D(b.frame.basis,p+UP*w.y*.5)
		var part:={"id":0,"role":"heap","label":"堆积瓦砾","hp":.82,"max_hp":.82,"dead":false,
			"bounds":box,"shapes":[[Transform3D.IDENTITY,box,0.]]}
		var outer:=frame*box
		cell.heap=f.sites.size()
		f._register({"id":f.sites.size(),"kind":"heap","label":"堆积瓦砾","pos":p,"bounds":outer,
			"frame":frame,"inv":frame.inverse(),"parts":[part],"dead":false,"node":null,
			"pile":mesh,"slot":mesh.visible_instance_count-1},outer)

# Blast damage and the terrain crater are resolved separately. Re-seat
# both the visible rubble and its surviving hard cover after excavation.
func excavate(point:Vector3,reach:float):
	if not _touched:return
	for b in blocks.values():
		if b.lost==0 or b.frame.origin.distance_squared_to(point)>pow(reach+220.,2.):continue
		for c in b.cells.values():
			if not c.has("pile"):continue
			var center:Vector3=c.anchor
			if Vector2(point.x-center.x,point.z-center.z).length_squared()>pow(reach+6.,2.):continue
			var h:float=f.terrain.height_at(center)
			if h>=center.y:continue
			var tf:Transform3D=c.pile.get_instance_transform(c.slot)
			tf.origin.y=h
			c.pile.set_instance_transform(c.slot,tf)
			if c.has("heap"):
				var s:Dictionary=f.sites[c.heap]
				s.pos.y=h
				s.frame.origin.y+=h-center.y
				s.inv=s.frame.inverse()
				s.bounds=s.frame*s.parts[0].bounds
			c.anchor.y=h

func advance(d:float):
	for i in range(falling.size()-1,-1,-1):
		var b:Dictionary=blocks[falling[i]]
		b.fall+=d
		var t:=minf(1.0,b.fall/2.36)
		# The upper tiers start failing first. Eject stone and dust along
		# the perimeter as the remaining mass comes down.
		var drop:=t*t
		if t>.075+b.pulses*.105 and f.g!=null and f.g.get("fx")!=null:
			b.pulses+=1
			var site:Dictionary=stones[b.sites[0]]
			var bounds:AABB=site.local
			var h:float=bounds.size.y*(1.-drop)
			for side in [-1,1]:
				var q:Vector3=bounds.get_center()+Vector3(bounds.size.x*.5*side,0,bounds.size.z*_dust.randf_range(-.46,.46))
				q.y=maxf(.4,h*.32)
				var point:Vector3=b.frame*q
				f.g.fx.smoke(point,6.5+5.5*t,false)
				f._scatter(point+UP*h*.28,site.pos,site,site.parts[0],1.3)
		var tf:=Transform3D(Basis(b.lean,drop*.085)*Basis.from_scale(Vector3(1.+drop*.024,1.-drop*.993,1.+drop*.024)),Vector3.DOWN*drop)
		for node in b.draw:
			node.transform=b.local*tf*b.local.affine_inverse()
		if t<1.0:continue
		for node in b.draw:node.hide()
		for id in b.sites:stones[id].dead=true
		for c in b.cells.values():
			if c.dead:continue
			c.dead=true
			_pile(b,c,false)
		b.lost=b.cells.size()
		destroyed+=1
		falling.remove_at(i)
