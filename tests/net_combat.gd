extends SceneTree

const Combat=preload("res://net_combat.gd")
const Flight=preload("res://flight.gd")
const DT:=1.0/60
var arena=Combat.new()
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",label)

func plane(id:int,side:int,p:Vector3,bot:=false,yaw:=0.0)->Dictionary:
	var f=Flight.new()
	f.japanese=side==1
	f.state="air"
	f.p=p
	f.heading=yaw
	f.speed=100
	f.vel=f.forward()*f.speed
	f.flaps=0
	f.gear=0
	f.attitude()
	var a={"id":id,"team":side,"slot":(id-1)%4,"bot":bot,"f":f,"kills":0,"deaths":0,"weapon":"rocket"}
	arena.reset_pilot(a)
	return a

func live_fire():
	arena.setup("air")
	var own=plane(1,0,Vector3(0,200,0))
	var ally=plane(2,0,Vector3(0,200,-140))
	var target=plane(5,1,Vector3(0,202,-342))
	var group={1:own,2:ally,5:target}
	own.shoot=true
	arena.step(DT,group)
	check(own.f.ammo.gun==479 and arena.shots.size()==1,"only the server creates rounds")
	arena.step(DT,group)
	check(own.f.ammo.gun==479 and target.attacker==0,"cooldown and flight time")
	for i in 180: arena.step(DT,group)
	check(target.attacker==1 and target.f.state=="dead","enemy down with authoritative source")
	check(ally.f.hp==Flight.HEALTH and ally.attacker==0,"friendly pass-through")
	check(own.kills==0 and target.deaths==0,"room owns scoring")
	arena.clear_owner(own.id,group)
	check(target.attacker==0 and arena.shots[0].owner==0,"seat turnover does not transfer pending kill credit")
	own.f.hp.guns=0
	var left:int=own.f.ammo.gun
	for i in 90: arena.step(DT,group)
	check(left==own.f.ammo.gun,"disabled cannon")
	own.drop=true
	for k in ["torpedo","bomb","unknown"]:
		own.weapon=k
		arena.step(DT,group)
	check(own.f.ammo.bomb==2 and own.f.ammo.torpedo==1,"airfield loadout validation")
	own.weapon="rocket"
	arena.step(DT,group)
	check(own.f.ammo.rocket==7 and arena.shots[0].k=="rocket","airfield rockets enabled")
	arena.reset_pilot(own)
	check(own.heat==0 and own.rack_cd==0 and own.attacker==0 and not own.drop,"clean respawn")
	own.f.state="parked"
	own.drop=true
	arena.step(DT,group)
	check(own.f.ammo.rocket==7,"no deck launch of weapons")

func ships():
	arena.setup("fleet")
	var cv=arena.ships[1]
	check(arena.ships.size()==8 and cv.kind=="carrier" and cv.team==1,"fleet layout")
	var bomber=plane(1,0,cv.pos+Vector3(0,116,400))
	bomber.f.variant=1
	bomber.f.ammo=Flight.stores(1,0,false,false)
	bomber.weapon="bomb"
	bomber.drop=true
	arena.step(DT,{1:bomber})
	bomber.drop=false
	check(cv.hp==1 and bomber.f.ammo.bomb==3,"dive bomber releases one of four before impact")
	for i in 360: arena.step(DT,{})
	check(cv.hp<1 and cv.parts.deck<1 and cv.parts.engine<1 and cv.fire>0 and cv.flood>0,"deck and compartments damaged")
	check(cv.usable() and cv.vel==Vector3.FORWARD*11 and absf(cv.pos.z+11*361*DT)<0.02,"damaged carrier remains operational")
	var before:float=cv.hp
	var pt:Vector3=cv.pos+Vector3(-100,30,0)
	var air=plane(2,0,pt,false,PI/2)
	air.weapon="torpedo"
	air.drop=true
	air.f.p.y=80
	arena.step(DT,{2:air})
	check(air.f.ammo.torpedo==1,"torpedo height check")
	air.f.p.y=13
	arena.step(DT,{2:air})
	air.drop=false
	for i in 220: arena.step(DT,{})
	check(air.f.ammo.torpedo==0 and before-cv.hp<0.03,"unarmed direct hit")
	arena.setup("fleet")
	cv=arena.ships[1]
	air=plane(2,0,cv.pos+Vector3(-480,12,-159),false,PI/2)
	air.f.variant=2
	air.f.ammo=Flight.stores(2,0,false,false)
	air.weapon="torpedo"
	air.drop=true
	arena.step(DT,{2:air})
	for i in 200: arena.step(DT,{})
	var wet:=false
	for s in arena.shots:
		if s.k=="torpedo": wet=s.wet and absf(s.v.length()-26.0)<0.01
	check(wet,"water entry and wet-leg speed")
	for i in 815: arena.step(DT,{})
	check(cv.hp<0.8 and cv.parts.engine<1 and cv.flood>0,"armed torpedo strike")
	for i in 5: cv.damage(Vector3(0,16,75),"bomb",2)
	arena.step(DT,{})
	check(cv.sinking and not cv.usable() and cv.hp==0 and cv.owner==2,"carrier destroyed by structural loss")
	var y:float=cv.pos.y
	arena.step(DT,{})
	check(cv.pos.y<y,"sinking state advances")
	check(arena.ships[0].hp==1 and arena.ships[0].usable(),"home not credited as enemy")

func defensive_fire():
	arena.setup("air")
	var airport=arena.ships[0]
	airport.damage(Vector3.ZERO,"bomb",5)
	check(airport.hp==1 and airport.usable() and airport.vel==Vector3.ZERO,"permanent runway")
	var enemy=plane(5,1,airport.pos+Vector3(350,175,-150),false,PI/2)
	arena.step(DT,{5:enemy})
	check(arena.shots.size()==1 and arena.shots[0].k=="aa" and arena.shots[0].team==0,"airport anti-aircraft protection")
	arena.setup("fleet")
	for s in arena.ships:
		if s.team==1: s.parts.aa=0
	enemy=plane(1,0,arena.ships[1].pos+Vector3(0,220,100))
	arena.step(DT,{1:enemy})
	check(arena.shots.is_empty(),"disabled batteries")
	var shells:=false
	var damage:=false
	for i in 60*55:
		arena.step(DT,{})
		if i%30==0:
			for s in arena.shots:
				if s.k=="shell": shells=true
	for s in arena.ships:
		if s.hp<1: damage=true
	check(shells and damage,"naval salvos inflict real damage")

func pressure():
	arena.setup("air")
	var players:={}
	for i in 8:
		var a=plane(i+1,0 if i<4 else 1,Vector3(i*120,1000,0))
		a.shoot=true
		players[a.id]=a
	var peak:=0
	for i in 400:
		arena.step(DT,players)
		peak=maxi(peak,arena.shots.size())
	check(peak==90 and arena.events.size()<=96,"bounded snapshot")
	check(players[1].f.ammo.gun==players[8].f.ammo.gun and players[1].overheated,"all players fire and overheat")
	for a in players.values(): a.shoot=false
	for i in 360: arena.step(DT,players)
	check(arena.shots.is_empty() and not players[8].overheated,"rounds retire and cannons cool")

func bots():
	arena.setup("air")
	var bot=plane(1,0,Vector3(0,230,550),true)
	var opponent=plane(5,1,Vector3(0,230,-550),true,PI)
	for i in 1200: arena.step(DT,{1:bot,5:opponent})
	check(bot.f.ammo.gun<480 and opponent.f.ammo.gun<480,"mutual fighter intercept")
	check(bot.attacker==5 or opponent.attacker==1,"fighter hits")
	arena.setup("fleet")
	var pilots:={}
	for side in 2:
		var id:=1+side*4
		var b=plane(id,side,arena.ships[side].pos+Vector3(0,220,-570),true)
		pilots[id]=b
	# Isolate attack guidance from unrelated gunfire in this trial.
	for ship in arena.ships:
		ship.parts.aa=0
		ship.parts.guns=0
	var landed:={}
	for i in 60*220:
		arena.step(DT,pilots)
		for a in pilots.values():
			if a.bot_return: landed[a.id]=true
		if landed.size()==2: break
	for a in pilots.values():
		var victim=arena.ships[1-a.team]
		print("BOT ",a.team," stores ",a.f.ammo.bomb," carrier ",victim.hp," role ",a.bot_role," return ",a.bot_return)
		check(a.f.ammo.bomb==0 and victim.hp<0.86,"automatic attack run")
		check(landed.has(a.id),"returns to own formation")

func bomb_ports():
	arena.setup("fleet")
	var plane_=plane(1,0,Vector3(0,930,0))
	var f=plane_.f
	f.variant=1
	f.ammo=Flight.stores(f.variant,0,false,false)
	plane_.weapon="bomb"
	plane_.drop=true
	for remaining in [4,3,2,1]:
		arena._fire(plane_,0.5)
		var released:Vector3=arena._live[-1].pos
		check(released.is_equal_approx(f.p+f.body*Flight.bomb_port(remaining)) and f.ammo.bomb==remaining-1,"matched live rack "+str(remaining))
		arena._fire(plane_,DT)
		check(f.ammo.bomb==remaining-1,"rack cooldown")
	arena._fire(plane_,0.5)
	check(arena._live.size()==4,"cannot release from empty rack")

func run():
	bomb_ports()
	live_fire()
	ships()
	defensive_fire()
	pressure()
	bots()
	print("NET COMBAT ",checks-failed," / ",checks)
	quit(int(failed>0))
