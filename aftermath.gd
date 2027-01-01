extends RefCounted
# Wrecks share the vessel hit boxes used by projectiles. An impact is resolved
# exactly once. Mission-only failures do not throw an intact plane into a dive.
var g
var impact_time:=-1.0
var age:=0.0
var vent:=Vector3.ZERO
var struck
var grounded:=false
var point:=Vector3.ZERO
var anchor:=Vector3.ZERO
var report:=""
var side:=1.0
var trail:=Vector3.BACK
var accelerating:=false

func _init(game):
	g=game

func sweep(a:Vector3,b:Vector3,dt:float,include_home:bool) -> Array:
	if g.land!=null:
		var soil:Array=g.land.trace(a,b,1.35)
		if not soil.is_empty(): return [null,"ground",soil[0],soil]
	if minf(a.y,b.y)>64: return []
	var nearest:=INF
	var result:=[]
	for ship in g.ships:
		if ship.sinking or (ship==g.home and not include_home): continue
		# Account for the moving hull in the ship's current frame.
		var start:Vector3=a+ship.vel*dt
		var hit:Array=ship.segment(start,b,1.45)
		if hit.is_empty(): continue
		var dist:float=hit[1].distance_squared_to(ship.local(start))
		if dist<nearest:
			nearest=dist
			result=[ship,hit[0],hit[1]]
	if b.y<=1.35:
		var u:=clampf((a.y-1.35)/maxf(a.y-b.y,0.001),0,1)
		var surface:=a.lerp(b,u)
		if a.distance_squared_to(surface)<nearest:
			surface.y=0
			return [null,"",surface]
	return result

func _apply(hit:Array,velocity:Vector3,player:bool,stores:float)->Vector3:
	var ship=hit[0]
	var p:Vector3=hit[2]
	if hit[1]=="ground":
		if player:
			grounded=true
			report="撞击陆地 · 残骸起火"
		g.land.hit(hit[3],"impact",0 if player else 2)
		return p
	if ship!=null:
		var relative:Vector3=velocity-ship.vel
		var factor:=clampf(0.12+relative.length_squared()/14900.0+stores,0.14,1.85)
		var broken:Array=ship.damage(hit[1],p,"impact",factor)
		ship.fire=maxf(ship.fire,minf(0.82,factor*0.47))
		if player:
			report="撞击"+ship.label+" · "+ship.CNAME[hit[1]]+("损毁" if hit[1] in broken else "起火")
		# Only the swept aircraft centre needs the safety radius. Place the
		# visual contact on the surface after damage has been resolved.
		if hit[1]=="deck":
			p.y=minf(p.y,ship.height)
			if ship.kind=="carrier":
				p.x=clampf(p.x,-ship.beam*0.5,ship.beam*0.5)
				p.z=clampf(p.z,-ship.length*0.5,ship.length*0.5)
				ship.model.mark_flight_deck(p)
		p=ship.model.transform*p
	elif player:
		report="坠入海面"
	g.wreckage.impact(p,velocity,ship,player,g.fx)
	if player or g.f.p.distance_to(p)<480:
		g.sound.at("boom" if ship!=null else "splash",p,0.95 if player else 0.63)
	return p

func falling_ai(a,old:Vector3,d:float)->bool:
	var hit:=sweep(old,a.pos,d,true)
	if hit.is_empty(): return false
	_apply(hit,a.vel,false,0.19 if a.bomber else 0.04)
	a.gone=true
	a.model.visible=false
	return true

func begin(old:Vector3,d:float,hit:Array):
	var f=g.f
	g.mode="crash"
	g.guidance=false
	g.view=0
	g.rear=false
	g.zoom=false
	g.cockpit.visible=false
	g.aircraft.visible=true
	g.capture()
	g.sound.motor(0,false)
	side=-1.0 if f.hp.left<f.hp.right or (f.hp.left==f.hp.right and f.bank<0) else 1.0
	trail=Vector3(-sin(f.heading),0,cos(f.heading))
	if hit.is_empty(): hit=sweep(old,f.p,d,true)
	# Touchdown uses the tyre height, just above the centre-line collision radius.
	if hit.is_empty() and not f.runway and absf(f.p.x-g.home.pos.x)<18.4 and absf(f.p.z-g.home.pos.z)<=127:
		if f.p.y-g.home.pos.y<=f.contact_height() or f.reason=="撞击舰岛":
			var local:Vector3=g.home.local(f.p)
			if f.reason!="撞击舰岛": local.y=g.home.height
			hit=[g.home,"bridge" if f.reason=="撞击舰岛" else "deck",local]
	if not hit.is_empty(): _impact(hit)
	else:
		vent=Vector3(0.0,0.35,3.35) if f.hp.tail<=0 else Vector3(side*1.85,0.09,0)
		g.fx.falling_trail(f.p+f.body*vent,f.vel,d,true)
	look(0.0)

func _impact(hit:Array):
	if impact_time>=0: return
	impact_time=0.0
	struck=hit[0]
	var ammo:Dictionary=g.f.ammo
	var fuel_load:float=g.f.fuel*0.08+ammo.bomb*0.075+ammo.torpedo*0.14+ammo.rocket*0.01
	point=_apply(hit,g.f.vel,true,fuel_load)
	anchor=struck.model.transform.affine_inverse()*point if struck!=null else point
	g.aircraft.visible=false
	g.f.p=point

func skip():
	if g.mode!="crash": return
	if impact_time>=0: g.finish_crash()
	else: accelerating=true

func step(d:float):
	var f=g.f
	age+=d
	if impact_time>=0:
		impact_time+=d
		if struck!=null: point=struck.model.transform*anchor
		if impact_time>=4.25: skip()
		return
	var old:Vector3=f.p
	f.vel*=exp(-0.053*d)
	f.vel.y-=9.81*d
	f.p+=f.vel*d
	f.bank+=side*d*minf(2.25,0.48+age*0.86)
	f.pitch=move_toward(f.pitch,atan2(f.vel.y,Vector2(f.vel.x,f.vel.z).length())-0.17,d*0.88)
	f.body=Basis(Vector3.UP,-f.heading)*Basis(Vector3.RIGHT,f.pitch)*Basis(Vector3.BACK,-f.bank)
	f.rpm=move_toward(f.rpm,0,d*0.48)
	g.sync_model()
	var hit:=sweep(old,f.p,d,true)
	if not hit.is_empty(): _impact(hit)
	else: g.fx.falling_trail(f.p+f.body*vent,f.vel,d,true)

func look(d:float):
	var after:=impact_time>=0
	var focus:Vector3=point+Vector3.UP*3.4 if after else g.f.p+g.f.vel*0.075
	var pan:=clampf(impact_time*0.28,0,1)
	var arm:=trail.rotated(Vector3.UP,side*(0.46+pan*0.36))
	var offset:=arm*(32+pan*20 if after else 22.0)+Vector3.UP*(17+pan*8 if after else 7.8)
	# Leave room above the waterline for the crest, then settle on the debris.
	if after and struck==null and not grounded:
		var crest:=smoothstep(0.0,0.66,impact_time)*(1.0-smoothstep(1.65,3.25,impact_time))
		focus.y+=crest*4.1
		offset+=arm*crest*6.0
	var target:=focus+offset
	# Stay clear of the flight deck, including side-on impacts below it.
	for s in g.ships:
		var q:Vector3=s.local(target)
		if absf(q.x)<s.beam*0.62 and absf(q.z)<s.length*0.54:
			target.y=maxf(target.y,s.height+11.0)
	g.cam.near=0.35
	g.cam.fov=52.0
	g.cam.position=g.cam.position.lerp(target,1.0-exp(-7.0*d)) if d>0 else target
	g.cam.position.y=maxf(3.7,g.cam.position.y)
	if g.land!=null:
		g.cam.position.y=maxf(g.cam.position.y,g.land.terrain.height_at(g.cam.position)+4.0)
	g.cam.look_at(g.to_global(focus),Vector3.UP)
