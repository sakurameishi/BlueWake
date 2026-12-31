extends SceneTree
# End-to-end match authority without a window or a network listener.
const Room=preload("res://net_match.gd")
const Wire=preload("res://net_protocol.gd")
const Flight=preload("res://flight.gd")
const D:=1.0/60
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

func snapshot(room)->Dictionary:
	return Wire.decode(Wire.snapshot(room))

func controls(a)->Array:
	var f=a.f
	return [0,a.seq+1,a.generation,f.target_h,f.target_p,f.power,0,0,0,0,0,
		f.gear_cmd,f.flap_cmd,f.hook_cmd,int(f.brakes),0,0,0,a.loadout,0,0]

func manual_flight(kind:String):
	var room=Room.new(kind)
	var a=room.players[room.join(101,0)]
	var f=a.f
	var c:=controls(a)
	c.append(1)
	check(room.control(a.id,c) and not f.manual_flight,"deck ignores manual mode request")
	for seat in room.players.values():
		if seat.bot: seat.f.state="queued"
	f.state="air"
	f.p=Vector3(0,1600,0)
	f.brakes=false
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.power=1
	f.speed=140
	f.vel=f.forward()*f.speed
	f.attitude()
	c=controls(a)
	c.append(1)
	for value in [-1,2,0.5,NAN,null,"1",true]:
		var bad:=c.duplicate()
		bad[21]=value
		check(not room.control(a.id,bad) and a.seq==c[1]-1,"invalid mode ignored")
	var wrong:=c.duplicate()
	wrong[2]-=1
	check(not room.control(a.id,wrong) and not f.manual_flight,"stale generation cannot change mode")
	check(not room.control(a.id,c+[42]),"client cannot supply an extra pose")
	c[6]=0.8
	c[3]=PI
	c[4]=1.25
	check(room.control(a.id,c) and f.manual_flight and absf(f.target_p)<0.001,"manual flight starts from current attitude")
	check(not room.control(a.id,c.slice(0,21)) and f.manual_flight,"replayed assisted input ignored")
	for i in 300:
		if i%2==0:
			var stick:=controls(a)
			stick[6]=0.8
			stick.append(1)
			room.control(a.id,stick)
		room.step(D)
		if f.track.y.y< -0.95: break
	var state:=snapshot(room)
	var row=state.planes[a.id-1]
	check(Wire.valid_world(state,room.tick,kind) and row.manual and row.n==a.seq,"manual snapshot and input acknowledgment")
	var track:=Wire.track_basis(row.q)
	check(track.y.y< -0.94 and track.x.distance_to(f.track.x)<0.001 and track.z.distance_to(f.track.z)<0.001,"inverted quaternion round trip")
	check(absf(row.rates[0]*0.0001-f.roll_rate)<0.0001 and row.cmd[0]==800 and row.ng>0,"roll rate, surface and load retained")
	for extended in [true,false]:
		var exit:=controls(a)
		exit[3]=0
		exit[4]=0
		if extended: exit.append(0)
		check(room.control(a.id,exit) and a.seq==exit[1] and f.manual_flight,"inverted exit denied and acknowledged")
	for i in 30: room.step(D)
	check(f.manual_flight and f.track.y.y< -0.9 and absf(f.roll_cmd)<0.01,"input timeout neutralizes controls while inverted")
	f.track=Basis.IDENTITY
	f.roll_rate=0
	f.attitude()
	var level:=controls(a)
	level.append(0)
	level[3]=PI
	level[4]=1.25
	check(room.control(a.id,level) and not f.manual_flight and absf(f.target_p)<0.001 and absf(f.target_h)<0.001,"safe exit retains the server's course")
	check(room.control(a.id,controls(a)) and not f.manual_flight,"legacy assisted input still accepted")
	var before:=controls(a)
	before.append(1)
	room.control(a.id,before)
	room.leave(101)
	check(a.bot and not f.manual_flight and not snapshot(room).planes[a.id-1].has("q"),"AI handover clears manual state")

func full(kind:String):
	var room=Room.new(kind)
	var side:=[0,0]
	var queued:=0
	for i in 8:
		var id:int=room.join(100+i,1)
		var a=room.players[id]
		side[a.team]+=1
		if a.f.state=="queued": queued+=1
		check(not a.bot and a.peer==100+i and abs(side[0]-side[1])<=1,"balanced joins")
		check(room.join(100+i,0)==id,"same connection keeps the same aircraft")
	check(side==[4,4] and queued==6 and room.join(900,1)==0,"four per team and one occupied deck each")
	var state:=snapshot(room)
	check(state.planes.size()==8 and state.ships.size()==(2 if kind=="air" else 8),"mode-specific world snapshot")
	var id:int=room.join(100,0)
	var a=room.players[id]
	check(a.f.state=="deck" and a.f.japanese and a.f.runway==(kind=="air"),"selected side on right base")
	var ctrl:=controls(a)
	ctrl[18]=2
	room.control(a.id,ctrl)
	check(a.loadout==(1 if kind=="air" else 2) and a.f.ammo.torpedo==(0 if kind=="air" else 1),"deck loadout rules")
	room.players[1].attacker=a.id
	room.leave(100)
	check(room.players[1].attacker==0,"no outstanding kill transfer on disconnect")
	check(a.bot and a.f.state=="air" and a.peer==0,"automatic airborne replacement")
	check(a.loadout==(1 if kind=="air" else 0),"AI takes the default loadout")
	var back:int=room.join(901,0)
	check(back==id and not a.bot and a.peer==901,"new pilot joins the vacant team")
	for i in 8:
		var seat=room.players[i+1]
		if seat.f.state=="deck":
			var old:int=seat.generation
			var c:=controls(seat)
			c[5]=1
			c[14]=0
			c[9]=1
			room.control(seat.id,c.duplicate())
			room.step(D)
			check(seat.f.ground_v>0 and not seat.f.brakes,"deck launch starts from legitimate input")
			c[5]=0
			room.control(seat.id,c.duplicate())
			check(seat.f.power==1,"old command ignored")
			c[1]+=1
			c[2]=old-1
			room.control(seat.id,c.duplicate())
			check(seat.f.power==1,"old aircraft generation ignored")
			c[2]=old
			c[6]=NAN
			room.control(seat.id,c.duplicate())
			check(seat.f.power==1,"invalid command ignored")
	var departing:=0
	for i in 880:
		# The server drops stale controls. Refresh the elevator at 30 Hz
		# for the two taxiing pilots only, leaving the next pair braked.
		if i%2==0:
			for seat in room.players.values():
				if seat.f.state!="deck" or seat.f.brakes or seat.f.speed<seat.f.rotation_speed():continue
				var rotate:=controls(seat)
				rotate[8]=0.8
				room.control(seat.id,rotate)
		room.step(D)
		departing=0
		for seat in room.players.values():
			if seat.f.state=="air":
				departing+=1
				if seat.f.gear_cmd>0:
					var airborne:=controls(seat)
					airborne[11]=0
					room.control(seat.id,airborne)
		if departing==2:
			room.step(D)
			break
	var ready:=0
	for seat in room.players.values():
		if seat.f.state=="deck": ready+=1
	check(departing==2 and ready==2,"both teams launch and run their queue independently")
	check(room.players.size()==8,"no duplicated pilots")

func landing(kind:String):
	var room=Room.new(kind)
	var id:int=room.join(100,0)
	var a=room.players[id]
	var home=room.combat.ships[0]
	var f=a.f
	var runway:=kind=="air"
	f.state="air"
	f.launches=1
	f.brakes=false
	f.p=home.pos+Vector3(0,18.3,485 if runway else 119)
	f.speed=51
	f.power=0.24
	f.pitch=-0.057
	f.target_p=f.pitch
	f.hook=0 if runway else 1
	f.hook_cmd=f.hook
	f.vel=f.forward()*f.speed
	f.hp.right=0.92
	f.ammo.gun=14
	f.fuel=0.23
	f.attitude()
	var generation:int=a.generation
	var rolling:=false
	var arrest:=false
	var start:=-1
	var unchanged:=true
	for i in 750:
		if i%4==0:
			var c:=controls(a)
			c[10]=int(runway)
			room.control(id,c)
		room.step(D)
		if f.state=="rollout": rolling=true
		if f.state=="wire": arrest=true
		if f.state=="service":
			if start<0:
				start=i
				var snap:=snapshot(room)
				check(snap.planes[id-1].s=="service" and snap.planes[id-1].w==1000,"one second service visible over the wire")
			unchanged=unchanged and f.ammo.gun==14 and f.hp.right<1 and a.generation==generation
		if f.state=="deck":
			check(i-start==60,"replacement takes exactly one simulated second")
			break
	check(rolling and arrest!=runway and start>0 and unchanged,"ground contact and correct stopping mechanism")
	check(f.state=="deck" and f.brakes and f.recoveries==1 and f.hp==Flight.HEALTH and f.fuel==1.0 and f.ammo.gun==(720 if runway else 480),"fresh aircraft in launch position")
	check(a.deaths==0 and a.generation==generation+1,"successful landing is not a death")
	print("RECOVERY ",kind," generation ",a.generation," state ",f.state," service frame ",start)

func duel():
	var room=Room.new("air")
	var left=room.players[room.join(21,0)]
	var right=room.players[room.join(22,1)]
	for a in room.players.values():
		if a.bot:
			a.f.state="queued"
			continue
		var f=a.f
		f.state="air"
		f.gear=0
		f.gear_cmd=0
		f.flaps=0
		f.flap_cmd=0
		f.speed=101
		f.p=Vector3(0,301,-330) if a.team else Vector3(0,300,0)
		f.vel=f.forward()*f.speed
		f.power=0.68
		f.attitude()
	var hits:=false
	var ammo:=false
	var damage:=false
	for i in 280:
		if i%3==0:
			var c:=controls(left)
			c[16]=1
			room.control(left.id,c)
		room.step(D)
		if i%3==0:
			var state:=snapshot(room)
			ammo=ammo or (state.planes[left.id-1].a[0]<720 and not state.shots.is_empty())
			damage=damage or state.planes[right.id-1].hp.min()<1000
			for e in state.events:
				if e[0]=="hit" and e[2]==left.id: hits=true
			check(room.combat.events.is_empty(),"event batch consumed exactly once")
		if right.f.state=="dead": break
	check(ammo and damage and hits,"authoritative ammo, projectile and damage replication")
	check(right.f.state=="dead" and left.kills==1 and right.deaths==1 and room.score==[1,0],"one fighter kill, one point")
	var old:int=right.generation
	for i in 599: room.step(D)
	check(right.f.state=="dead" and right.generation==old and left.kills==1,"recovery timer prevents repeated scoring")
	room.step(D)
	check(right.f.state=="deck" and right.generation==old+1 and right.f.hp==Flight.HEALTH and right.attacker==0,"server respawn after ten seconds")
	var state:=snapshot(room)
	check(state.planes[left.id-1].k==1 and state.planes[right.id-1].d==1 and state.score[0]==1,"scores replicated")
	room.score[0]=room.TARGET
	room.step(D)
	check(room.winner==0 and room.restart_in==15.0 and snapshot(room).winner==0,"air battle score limit")
	for i in 901: room.step(D)
	check(room.round_id==2 and room.winner<0 and room.players[left.id].peer==21 and room.score==[0,0],"automatic rematch retains pilots and clears score")
	room.elapsed=room.ROUND_SECONDS
	room.step(D)
	check(room.winner==2,"equal scores at time limit")

func fleet():
	var room=Room.new("fleet")
	var cv=room.combat.ships[1]
	var attack:=false
	var exchanged:=false
	var releases:=[0,0]
	for i in 60*100:
		room.step(D)
		for a in room.players.values():
			if a.bot_role=="strike": attack=true
			if a.f.ammo.gun<480: exchanged=true
		for e in room.combat.events:
			if e[0]=="release": releases[room.players[e[2]].team]+=1
		room.combat.events.clear()
		if exchanged and releases.min()>0: break
	print("FLEET AI releases ",releases," score ",room.score)
	check(attack and exchanged,"AI can dispatch attack aircraft and intercept")
	check(releases.min()>0,"each team reached bomb release")
	for i in 6: cv.damage(Vector3(0,16,75),"bomb",1)
	room.step(D)
	var snap:=snapshot(room)
	check(room.winner==0 and snap.ships[1].sink and snap.ships[1].parts.min()==0,"flagship loss ends fleet battle")
	check(room.combat.ships[0].usable(),"opposing flagship survived")

func queues():
	var room=Room.new("air")
	var first=room.players[room.join(38,0)]
	room.join(39,1)
	var next=room.players[room.join(40,0)]
	first.age=25.2
	room.step(D)
	check(first.f.state=="queued" and next.f.state=="deck","idle runway slot yields to waiting players")
	var a=room.players[room.join(41,1)]
	check(a.f.state=="queued","other runway is independent")
	room.leave(39)
	room.step(D)
	check(a.f.state=="deck","departure queue survives disconnect")
	var permit:=controls(a)
	permit[15]=1
	permit[17]=1
	a.f.state="air"
	a.f.p.y=280
	a.f.speed=98
	a.f.vel=Vector3.FORWARD*98
	room.control(a.id,permit)
	room.step(D)
	check(a.f.ammo.bomb==0 and room.combat.shots.is_empty(),"air mode rejects offensive naval ordnance")

func variants(kind:String):
	var r=Room.new(kind)
	var seat=r.players[r.join(301,0)]
	var f=seat.f
	var origin:int=seat.generation
	var apron:=kind=="air"
	for v in [1,2,0,1]:
		var c:=controls(seat)+[0,v]
		check(r.control(seat.id,Wire.read(Wire.small(c))) and f.variant==v,kind+" accepted model "+str(v))
		check(f.ammo==Flight.stores(v,seat.loadout,false,apron) and seat.generation==origin,kind+" kit follows type without extra sortie")
		if apron:check(f.ammo.bomb==0 and f.ammo.torpedo==0,kind+" runway limits stores to guns and rockets")
		var state:=snapshot(r)
		check(Wire.valid_world(state,r.tick,kind) and state.planes[seat.id-1].variant==v,kind+" variant reaches the frame")
		state.planes[seat.id-1].erase("variant")
		check(not Wire.valid_world(state,r.tick,kind),kind+" missing model rejected")
	for invalid in [-1,3,1.5,INF,null,"2",true]:
		check(not r.control(seat.id,controls(seat)+[0,invalid]),kind+" invalid type rejected")
	check(r.control(seat.id,controls(seat)) and f.variant==1,kind+" legacy packet retains bomber")
	f.ground_v=0.7
	var change:=controls(seat)+[1,2]
	change[18]=2
	check(r.control(seat.id,change) and f.variant==1 and seat.loadout!=2,kind+" no switching while rolling")
	f.ground_v=0.0
	f.brakes=false
	check(r.control(seat.id,controls(seat)+[0,2]) and f.variant==1,kind+" no switching before stopping on brakes")
	f.state="air"
	f.p.y=158.0
	f.speed=105.0
	f.vel=f.forward()*f.speed
	f.ammo.gun-=2
	var saved:Dictionary=f.ammo.duplicate()
	change=controls(seat)+[1,2]
	change[14]=1
	change[18]=2
	check(r.control(seat.id,change) and f.variant==1 and f.ammo==saved and f.manual_flight,kind+" airborne model locked, direct controls retained")
	f.state="rollout"
	f.brakes=true
	check(r.control(seat.id,controls(seat)+[0,0]) and f.variant==1,kind+" no switching on rollout")
	r.leave(301)
	check(f.variant==0 and seat.bot,kind+" no stale model on handover")

func run():
	for kind in ["air","fleet"]:
		variants(kind)
		full(kind)
		landing(kind)
		manual_flight(kind)
	queues()
	duel()
	fleet()
	print("NET MATCH ",checks-failed," / ",checks)
	quit(int(failed>0))
