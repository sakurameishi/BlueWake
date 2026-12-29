extends RefCounted

var model
var pos:Vector3
var vel:Vector3
var kind:String
var label:String
var hp := {"engine":1.0,"left":1.0,"right":1.0,"tail":1.0,"gear":1.0,"hook":1.0,"fuel":1.0,"guns":1.0}
var heading:float
var bank := 0.0
var pitch := 0.0
var dead := false
var gone := false
var age := 0.0
var smoke_time := 0.0
var attack_time := 0.0
var burst := 0
var egress := 0.0
var slot := 1.0
var bomber := false
var returning := false
var launched := false
var by_player := false

func setup(mesh, type:String, xyz:Vector3, direction:float, side:float):
	model = mesh
	kind = type
	bomber = type=="bomber"
	slot = side
	label = "双发轰炸机" if bomber else "舰载战斗机"
	pos = xyz
	heading = direction
	vel = -Basis(Vector3.UP,-heading).z*(85 if bomber else 103)
	model.build(type)
	model.transform = Transform3D(Basis(Vector3.UP,-heading),pos)
	attack_time = randf_range(1.0,4.0)
	model.pose(0,0.9,0,0,0,0,0,{},hp)

func hit(pt:Vector3, weapon:String, player:bool, g):
	if dead: return
	var loc:Vector3 = model.transform.basis.transposed()*(pt-pos)
	var part := "engine"
	if absf(loc.x)>(2.45 if bomber else 1.46): part = "left" if loc.x<0 else "right"
	elif loc.z>1.8: part = "tail"
	elif loc.z>0: part = "fuel"
	var hit_power:float = (2.2 if weapon=="rocket" else (0.43 if weapon=="gun" else 0.26)) / (1.48 if bomber else 1.0)
	hp[part] = maxf(0,hp[part]-hit_power)
	if player: by_player = true
	if hp[part]<=0 or (hp.engine+hp.left+hp.right+hp.tail+hp.fuel)<3.28:
		dead = true
		if by_player:
			g.f.aces += 1
			g.f.notify("击落  /  "+label)
		g.fx.explode(pos,5.0)

func update(d:float,g):
	if gone: return
	age += d
	smoke_time -= d
	attack_time -= d
	egress -= d
	if dead:
		vel.y -= d*14
		vel.x *= 1-d*0.23
		vel.z *= 1-d*0.23
		bank += d*1.85*signf(slot)
		pitch -= d*0.47
	elif g.combat:
		var desired:Vector3
		var speed := 87.0 if bomber else 113.0
		speed *= (0.68+0.32*hp.engine)
		if bomber:
			desired = g.home.pos+Vector3(slot*6,230,0)
			var impact_t := sqrt(maxf(0.0,(pos.y-16)*2/9.81))
			desired += g.home.vel*impact_t
			var drop:Vector3 = pos+vel*impact_t
			if not returning and (drop-desired).length()<50:
				g.war.spawn("raid",pos,vel,2,14.0)
				returning = true
			if pos.z>g.home.pos.z+300: returning = true
			if returning:
				desired = g.flagship.pos+Vector3(slot*130,370,-1250)
				if pos.distance_to(desired)<480 and g.flagship.usable(): returning = false
		else:
			var dist:float = pos.distance_to(g.f.p)
			var lead:Vector3 = g.f.p+g.f.vel*clampf(dist/560.0,0,3.0)
			desired = lead+Vector3(slot*clampf((dist-430)*0.23,0,275),clampf((dist-370)*0.15,0,260),0)
			if dist<138 and egress<0:
				egress = 4.8
				slot = -slot
			if egress>0 or g.f.state!="air":
				desired = pos+vel*3.4 + Vector3(slot*280,230,0)
				if g.f.state!="air": desired = g.home.pos+Vector3(720*sin(age*0.3),340,720*cos(age*0.3))
			if attack_time<=0 and g.f.state=="air" and dist<780 and dist>95 and vel.normalized().dot((lead-pos).normalized())>0.93:
				var aim:Vector3 = lead-pos+Vector3(randf_range(-19,19),randf_range(-13,13),randf_range(-19,19))
				g.war.spawn("enemy",pos,aim.normalized()*555,2,1.65)
				burst += 1
				attack_time = 0.14
				if burst>=4:
					burst = 0
					attack_time = 3.1
		if launched and age<6:
			speed = 62+age*5
			desired = pos + g.flagship.vel.normalized()*420 + Vector3.UP*112
		var delta := desired-pos
		var yaw := wrapf(atan2(delta.x,-delta.z)-heading,-PI,PI)
		var omega := (0.147 if bomber else 0.33)*minf(hp.left,hp.right)
		bank = move_toward(bank,clampf(yaw*2.7,-1,1)*(0.6 if bomber else 1.15),1.4*d)
		heading += clampf(yaw,-omega*d,omega*d)
		var climb := clampf(atan2(delta.y,maxf(75,Vector2(delta.x,delta.z).length())),-0.41,0.48)
		if pos.y<48 and not launched: climb = maxf(0.22,climb)
		pitch = move_toward(pitch,climb,d*0.39)
		vel = Vector3(sin(heading)*cos(pitch),sin(pitch),-cos(heading)*cos(pitch))*speed
		pos += vel*d
		if pos.distance_to(g.f.p)<7.4 and g.f.state=="air":
			g.f.die("空中相撞")
			dead = true
		if age>6: launched = false
	if dead: pos += vel*d
	if pos.y<=0 or pos.distance_to(g.home.pos)>28000:
		gone = true
		model.visible = false
		g.fx.splash(pos,4)
		return
	if (dead or hp.engine<0.59 or hp.fuel<0.7) and smoke_time<=0:
		smoke_time = 0.115
		g.fx.smoke(pos,1.9,dead)
	model.transform = Transform3D(Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-bank),pos)
	if g.frames%3==0: model.pose(g.t,0 if dead else 0.95,0,0,0,bank,pitch,{},hp)
