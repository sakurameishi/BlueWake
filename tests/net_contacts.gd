extends SceneTree
# Real localhost peer links. Match frames only at identical server ticks.
const Link=preload("res://net_link.gd")
const Plan=preload("res://sandbox_plan.gd")
const Ground=preload("res://sandbox_ground.gd")
const EXPECTED:=[[252,10,5],[248,7,9]]
var checks:=0
var fails:=0
var high_tank:=-1
var firing_tank:=-1
var high_combatant:=-1
var valid_ids:=true

func check(value:bool,why:String):
	checks+=1
	if value:return
	print("FAIL ",why)
	fails+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or OS.get_environment("BLUEWAKE_BIND")!="127.0.0.1" or OS.get_environment("BLUEWAKE_PASSWORD").is_empty():
		quit(2)
		return
	Engine.max_fps=60
	call_deferred("run")

func roster(rows:Array)->bool:
	# Positions and casualties change, the roster indices do not. Check all
	# slots including infantry 512–514 and Japanese armor 515–521.
	var index:=0
	for team in 2:
		for kind in 3:
			for n in EXPECTED[team][kind]:
				if index>=rows.size() or ((int(rows[index])>>32)&7)!=(team|(kind<<1)):return false
				index+=1
	return index==rows.size()

func contact_evidence(ground:Array):
	# Only count evidence on identical, tick-matched snapshots. A rifle
	# exchange has a distinct shooter and target on opposing teams.
	var units:Array=ground[1]
	for packed in ground[6]:
		var a:=int(packed)&Ground.SLOT_MASK
		var b:=int(packed)>>Ground.SLOT_BITS
		if a>=units.size() or b>=units.size():
			valid_ids=false
			continue
		var shooter:=int(units[a])
		var target:=int(units[b])
		if ((shooter>>33)&3)!=0 or ((target>>33)&3)==1 or ((shooter^target)&(1<<32))==0:
			valid_ids=false
			continue
		if maxi(a,b)>255:high_combatant=maxi(a,b)
	# Only tanks have secondary gun stations in this stream. The main
	# muzzle flag and the first two (non-roof) MG counters prove ground
	# engagement, excluding AA fire aimed at passing aircraft.
	for row in ground[8]:
		var id:=int(row[0])
		if id>=units.size() or ((int(units[id])>>33)&3)!=1 or row.size()<3:
			valid_ids=false
			continue
		if id>=512:high_tank=id
		if (int(units[id])&(1<<50))!=0 or (int(row[1])>>18)>0 or (int(row[2])>>18)>0:
			firing_tank=id

func run():
	var addr:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
	var key:=OS.get_environment("BLUEWAKE_PASSWORD")
	var links:=[Link.new(),Link.new()]
	# The other live sandbox test uses Iwo Jima. Exercise Okinawa here.
	var plan:=Plan.defaults()
	plan.map="okinawa"
	links[0].open(addr,key,"sandbox",0,Plan.pack(plan))
	var invited:=false
	var samples:=[{},{}]
	var reports:=[false,false]
	var ready:=[false,false]
	var matched:=0
	var split:=false
	var identical:=true
	var valid:=true
	var foot_fire:=0
	var until:=Time.get_ticks_msec()+149000
	var last:=0
	while Time.get_ticks_msec()<until:
		await process_frame
		for side in 2:
			var peer=links[side]
			peer.poll()
			if not peer.reason.is_empty():
				print("FAIL peer ",side," ",peer.reason)
				quit(1)
				return
			if peer.frames.is_empty():continue
			if not invited:
				invited=true
				links[1].open(addr,key,"sandbox",1)
			var f:Dictionary=peer.frames.pop_back()
			if not ready[side]:
				ready[side]=true
				check(Plan.unpack(f.plan)==plan and roster(f.ground[1]),"side %d receives 500 riflemen, 17 vehicles and 14 AA guns in order"%side)
			var seat:Dictionary=f.planes[peer.slot-1]
			# Hold one newly joined player silent beyond the ordinary 9s
			# timeout to exercise a slow initial island scene build.
			if side!=0 or int(f.time)>=10700:peer.send([0,0,seat.gen,-1])
			peer.events.clear()
			var tick:=int(f.tick)
			last=int(f.time)
			if not f.has("contacts"):valid=false
			var mask:=int(f.get("contacts",0))
			if mask!=0:reports[side]=true
			foot_fire=maxi(foot_fire,int(f.ground[5]))
			if samples[1-side].has(tick):
				var other:Dictionary=samples[1-side][tick]
				matched+=1
				if f.ground!=other.ground or f.events!=other.events or f.shots!=other.shots:identical=false
				else:contact_evidence(f.ground)
				if int(other.get("contacts",0))!=mask:split=true
				samples[1-side].erase(tick)
			else:
				samples[side][tick]=f
				if samples[side].size()>24:samples[side].erase(samples[side].keys()[0])
		if last>=120000 or (foot_fire>12 and high_combatant>255 and firing_tank>=0 and split and reports[0] and reports[1] and matched>=100 and links[0].last_input>0):break
	print("CONTACT FRAMES ",matched," last_ms=",last," shots=",foot_fire," active=",reports," separate=",split,
		" roster=",EXPECTED," rifle_pair_max=",high_combatant," tank_id=",high_tank," tank_fired=",firing_tank)
	check(links[0].slot==1 and links[1].slot==5 and links[0].last_input>0,"two opposing seats after a slow island load")
	check(matched>=100 and identical,"ground coordinates, shots, damage and events match")
	check(valid and reports[0] and reports[1],"contact reports on both sides")
	check(split,"reports individualized by team")
	check(foot_fire>0,"real infantry exchange after disembarking")
	check(valid_ids and high_combatant>255,"ten-bit rifle exchanges keep opposing shooters and targets")
	check(high_tank>=512,"high-numbered Japanese tank stations retained")
	check(firing_tank>=0,"both peers see armored ground fire in the same tick")
	for link in links:link.close()
	print("NET CONTACTS ",checks-fails," / ",checks)
	quit(int(fails>0))
