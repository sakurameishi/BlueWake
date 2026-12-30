extends SceneTree
# Fixed-seed, isolated carrier intercepts and moving deck runs. No ship AA or
# player fire. Use the same flight, ordnance, collision and damage code as play.
const Game=preload("res://game.gd")
const DT=1.0/60.0
var g
var checks:=0
var errors:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		errors+=1
		print("FAIL ",label)

func setup(i:int):
	seed(781+i)
	g.japanese=i%2==1
	g.restart(false,false,"defend")
	g.combat=true
	g.f.state="air"
	g.f.p=Vector3(0,1100,4000)
	g.f.launches=1

func fly(a,p:Vector3,speed:float):
	a.staged=false
	a.state="mission"
	a.model.visible=true
	a.pos=p
	a.speed=speed
	a.vel=Vector3.FORWARD*speed
	a.model.position=a.pos

func intercept(i:int):
	setup(i)
	check(g.wing.dispatch("cap") and g.wing.fighters==8,"patrol drawn from reserves")
	var raid:=[]
	for n in 2:
		var a=g.allies[n]
		fly(a,Vector3(a.slot*130,260,0),104)
		var enemy=g.new_enemy("bomber",Vector3(a.slot*156+i*218,87+190*n,-2850-n*180),PI,a.slot)
		enemy.torpedo_run=n==0
		raid.append(enemy)
	for k in 60*32:
		g.home.pos+=g.home.vel*DT
		g.home.model.position=g.home.pos
		g.airborne_units(DT)
		g.war.step(DT)
		g.frames+=1
		if k==0:
			var first:int=g.allies[0].intercept_id
			var second:int=g.allies[1].intercept_id
			check(first>=0 and second>=0 and first!=second,"patrol splits two incoming threats")
		if g.wing.kills==2: break
		if k%120==0: await process_frame
	print("CAP ",i," kills ",g.wing.kills," launched ",int(raid[0].spent)+int(raid[1].spent))
	check(g.wing.kills==2 and raid[0].dead and raid[1].dead,"both hostile planes shot down")
	check(not raid[0].spent and not raid[1].spent,"intercept before ordnance release")
	check(g.f.aces==0,"no player credit for AI kills")

func strike(i:int):
	setup(i)
	var target=g.flagship
	target.course=Basis(Vector3.UP,PI*0.5*i/3.0)
	target.vel=-target.course.z*6.0
	target.pos=Vector3(10,0,-2900)
	target.model.transform=Transform3D(target.course,target.pos)
	g.selected=target
	check(g.wing.dispatch("strike") and g.wing.bombs==8,"finite strike stores")
	var a=g.allies[0]
	fly(a,Vector3(-160,180,0),94)
	g.allies[1].gone=true
	for k in 60*55:
		target.pos+=target.vel*DT
		target.model.position=target.pos
		g.wing.step(DT)
		g.war.step(DT)
		g.frames+=1
		if g.war.allied_hits==2 and a.returning: break
		if k%120==0: await process_frame
	print("STRIKE ",i," released ",2-a.stores.bomb," hits ",g.war.allied_hits)
	check(a.target==target and g.war.allied_ship_hits.get(target,0)==2,"both bombs hit moving target")
	check(a.stores.bomb==0 and a.returning,"attack exhausts stores and returns")

func escort():
	setup(0)
	g.f.p=Vector3(0,250,0)
	g.f.vel=Vector3.FORWARD*100
	g.open_chart()
	check(g.order("escort"),"manual escort order")
	g.close_chart()
	var a=g.allies[0]
	var b=g.allies[1]
	fly(a,Vector3(-125,310,650),110)
	fly(b,Vector3(125,310,650),110)
	var decoy=g.new_enemy("fighter",Vector3(-310,250,-200),0,-1)
	var threat=g.new_enemy("fighter",Vector3(25,250,490),0,1)
	check(a._screen(g)[0]==threat,"prioritize enemy on player's tail over nearer outbound contact")
	check(b._screen(g)[0]==decoy,"second pilot covers remaining enemy")
	threat.dead=true
	check(a._screen(g)[0]==decoy,"dead target releases assignment immediately")
	decoy.gone=true
	g.wing.deck_cd=0
	g.selected=g.flagship
	check(g.wing.dispatch("strike"),"manual strike order alongside escort")
	var bomber=g.allies[2]
	fly(bomber,Vector3(0,200,-2000),92)
	check(a._screen(g)[1]==g.f.p and b._screen(g)[1]==bomber.pos,"split cover for separated player and attack group")
	g.f.p=bomber.pos+Vector3.RIGHT*100
	check(a._screen(g)[1]==bomber.pos,"rejoin bomber screen in formation")
	g.open_chart()
	check(g.order("recall") and a.returning and b.returning and bomber.returning,"recall overrides combat orders")
	check(a.intercept_id==-1 and b.intercept_id==-1 and g.wing.bombs==10,"cancelled aircraft returns unused stores")
	g.close_chart()

func fire_discipline():
	setup(1)
	g.wing.dispatch("escort")
	var a=g.allies[0]
	var b=g.allies[1]
	fly(a,Vector3(0,250,0),110)
	fly(b,Vector3(0,250,-300),100)
	g.f.p=Vector3(0,250,-350)
	g.f.vel=Vector3.FORWARD*100
	g.new_enemy("fighter",Vector3(0,250,-610),PI,1)
	a._fighter(DT,g)
	check(g.war.shots.is_empty(),"hold fire across player")
	g.f.p.x=140
	a._fighter(DT,g)
	check(g.war.shots.is_empty(),"hold fire across wingman")
	b.pos.x=-140
	a._fighter(DT,g)
	check(g.war.shots.size()==1 and g.war.shots[0].wingman,"resume firing when clear")
	setup(2)
	g.selected=g.flagship
	g.wing.dispatch("strike")
	a=g.allies[0]
	fly(a,g.flagship.pos+Vector3(200,190,290),94)
	a.stores.bomb=1
	a.dropped=true
	a._strike(DT,g)
	check(a.stores.bomb==1 and g.war.shots.is_empty() and a.run_away>0,"hold second rack when deck moves away and set up another pass")

func launch():
	g.f.power=1.0
	g.f.operate(KEY_B,g.home)
	for k in 720:
		var pull:=0.8 if g.f.state=="deck" and g.f.p.z-g.home.pos.z-g.f.ground_v*DT < -82.0 else 0.0
		g.simulate(DT,0,0,0,pull)
		if g.f.state=="air" and g.f.since_launch>0: break
	check(g.combat and g.f.state=="air" and not g.wing.player_in_pattern(),"departure is not a recovery")

func dispatch():
	g.restart(false,false,"strike")
	check(not g.support_ordered and g.wing.active_count()==0,"no patrol before departure")
	launch()
	check(g.support_ordered and g.wing.active_count()==2 and g.wing.fighters==8,"automatic pair on first launch")
	if g.allies.size()<2: return
	var first=g.allies[0]
	var second=g.allies[1]
	check(first.order=="escort" and second.order=="escort" and first.staged and second.staged,"strike fighter screen waits for departure")
	for i in 60: g.simulate(DT)
	check(first.state=="launch" and second.staged,"stagger automatic launches")
	g.mode="reserve"
	g.replace_aircraft()
	check(g.f.state=="deck" and g.wing.deck_reserved(),"replacement reserves deck")
	for i in 300: g.simulate(DT)
	check(second.staged,"next launch waits while replacement is parked")
	launch()
	for i in 260: g.simulate(DT)
	check(g.allies.size()==2 and g.wing.fighters==8 and not second.staged,"replacement clears queue without spawning extra support")
	g.open_chart()
	check(g.order("recall") and first.returning and second.returning,"recall automatic support")
	g.close_chart()
	g.restart(false,false,"defend")
	g.open_chart()
	check(g.order("escort"),"manual order accepted during planning")
	g.close_chart()
	launch()
	check(g.wing.active_count()==2 and g.allies[0].order=="escort","preflight order overrides automatic CAP")
	g.restart(false,false,"defend")
	launch()
	check(g.wing.active_count()==2 and g.allies[0].order=="cap","automatic carrier patrol")
	g.open_chart()
	check(g.order("recall") and g.wing.fighters==10,"cancel staged patrol and recover stock")
	g.close_chart()
	for i in 30: g.simulate(DT)
	check(g.wing.active_count()==0,"cancelled patrol stays cancelled")
	g.restart(false,false,"recon")
	launch()
	check(g.wing.active_count()==1 and g.allies[0].order=="scout" and g.wing.fighters==9,"single automatic scout")
	g.f.p=g.home.pos+Vector3(0,82,720)
	g.f.since_launch=50.0
	check(g.wing.player_in_pattern() and g.wing.deck_reserved(),"real approach keeps deck priority")
	g.restart(true)
	g.launch_support()
	check(g.wing.active_count()==0 and g.wing.fighters==10,"training never launches support")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	dispatch()
	escort()
	fire_discipline()
	for i in 4: await intercept(i)
	for i in 4: await strike(i)
	print("WING AI ",checks-errors," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(errors>0))
