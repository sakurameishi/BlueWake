extends SceneTree
# Fragmentation, out-of-order datagrams, loss, replays and malformed snapshots.
const Wire=preload("res://net_protocol.gd")
const Match=preload("res://net_match.gd")
const Link=preload("res://net_link.gd")
const Plan=preload("res://sandbox_plan.gd")
const Ground=preload("res://sandbox_ground.gd")
var checks:=0
var failures:=0

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",what)

func pack(room,tick:int):
	room.tick=tick
	return Wire.fragment(Wire.snapshot(room),tick)

func feed(receiver,parts,last:int,mode:String)->Dictionary:
	var state:={}
	for part in parts: state=receiver.receive(part,100,last,mode)
	return state

func exercise(mode:String):
	var room=Match.new(mode)
	var link=Link.new()
	var rx=link.receiver
	for n in 180: room.step(1.0/60)
	var normal=pack(room,180)
	check(not feed(rx,normal,-1,mode).is_empty(),"normal "+mode)
	var f=room.players[1].f
	f.set_manual(true)
	f.track=Basis(Vector3.RIGHT,PI/2)*Basis(Vector3.BACK,-2.9)
	f.load_g=-1.25
	f.stall=0.62
	f.attitude()
	room.combat.shots.clear()
	for i in 90:
		room.combat.shots.append({"id":i+1,"team":i%2,"k":"gun","pos":Vector3(235*i,-i,i*11),"v":Vector3(i*53,i*9,-i*43)})
	for i in 96:
		room.combat.events.append(["flak",Vector3(i,-i,2*i),i%8])
	var busy=pack(room,183)
	print("UDP ",mode," normal=",normal.size()," busy=",busy.size()," max=",busy[0].size())
	check(busy.size()>1 and busy.all(func(p):return p.size()<=1150),"MTU safe")
	busy.reverse()
	check(rx.receive(busy[0],100,180,mode).is_empty(),"incomplete")
	var state:=feed(rx,busy,180,mode)
	check(state.get("tick")==183 and state.shots.size()==90 and state.events.size()>=96,"reversed and duplicated chunks")
	check(feed(rx,busy,183,mode).is_empty() and rx.pending.is_empty(),"old frame replay")
	check(feed(rx,busy,-1,"air" if mode=="fleet" else "fleet").is_empty(),"wrong game mode")
	check(not state.is_empty(),"world decoded")
	if state.is_empty(): return
	var pilot=state.planes[0]
	check(pilot.manual and pilot.ng==-1250 and pilot.stall==620 and Wire.track_basis(pilot.q).x.distance_to(f.track.x)<0.001,"vertical flight and negative load survive reassembly")
	for q in [null,[],[0,0,0,0],[0,1,0,0],[10000,10000,0,0],[0,0,1.5,10000],[0,0,0,10001]]:
		var broken:Dictionary=state.duplicate(true)
		broken.planes[0].q=q
		check(not Wire.valid_world(broken,183,mode),"malformed flight quaternion")
	for field in ["manual","s","rates","cmd","ng","stall","spd"]:
		var broken:Dictionary=state.duplicate(true)
		broken.planes[0][field]={"manual":false,"s":"deck","rates":[0,0,0,100001],"cmd":[-1001,0],"ng":10001,"stall":-1,"spd":-1}[field]
		check(not Wire.valid_world(broken,183,mode),"malformed manual data "+field)
	check(rx.receive(busy[0],100,180,mode).is_empty(),"loss")
	var fresh=pack(room,186)
	check(feed(rx,fresh,180,mode).get("tick")==186 and rx.pending.is_empty(),"newer complete frame discards older partial")
	check(feed(rx,busy.slice(1),186,mode).is_empty() and rx.pending.is_empty(),"late datagrams")
	for i in 9:
		var part:PackedByteArray=busy[0].duplicate()
		part.encode_u32(1,190+i)
		rx.receive(part,110,186,mode)
	check(rx.pending.size()==Wire.MAX_PENDING,"bounded receive buffer")
	rx.expire(110+Wire.TTL_MS,186)
	check(rx.pending.is_empty(),"partial timeout")
	rx.receive(busy[0],440,180,mode)
	link.close()
	check(rx.pending.is_empty(),"reconnect clears buffer")
	var wrong:PackedByteArray=busy.back().duplicate()
	wrong.encode_u32(5,Wire.MAX_BYTES+1)
	rx.receive(wrong,100,180,mode)
	wrong=busy.back().duplicate()
	wrong[9]=255
	rx.receive(wrong,100,180,mode)
	rx.receive(busy.back().slice(0,Wire.HEADER),100,180,mode)
	rx.receive(busy.back().slice(0,-1),100,180,mode)
	check(rx.pending.is_empty(),"invalid length, index and truncated header")
	var altered=Wire.fragment(Wire.world(state),189)
	check(feed(rx,altered,180,mode).is_empty(),"mismatched inner tick")
	for field in ["p","v","s","a","hp","id","load","gen","c","n","bot","br","power","manual","cmd","rates","ng","stall","spd"]:
		var bad:Dictionary=state.duplicate(true)
		bad.planes[1][field]=1 if field=="id" else null
		check(not Wire.valid_world(bad,183,mode),"malformed seat "+field)
	for field in ["k","team","parts","target","flood","hp","sink"]:
		var bad:Dictionary=state.duplicate(true)
		bad.ships[0][field]=[]
		check(not Wire.valid_world(bad,183,mode),"malformed hull "+field)
	for field in ["score","events","shots","planes","ships"]:
		var bad:Dictionary=state.duplicate(true)
		bad[field][0]={}
		check(not Wire.valid_world(bad,183,mode),"malformed row "+field)

func expanded_contact():
	# Exercise both halves of the packed shot independently of when the
	# last Japanese rifle section reaches a firefight in the live test.
	var plan:=Plan.defaults()
	for team in plan.teams:
		for k in ["rifle","tank","aa"]:team[k]=Plan.CAPS[k]
	var room=preload("res://sandbox_match.gd").new(plan)
	var frame:=Wire.frame_data(room,0)
	var ground:Array=frame.ground
	check(ground[1].size()==568 and ground[2].size()==60,"all AI slots and landing craft present")
	if ground[1].size()!=568 or ground[2].size()!=60:return
	# Slots 255 and 539 are the last riflemen on each side. Let some boats
	# leave in a different order from arrival, preserving the original IDs.
	ground[2]=[ground[2][0],ground[2][31],ground[2][32],ground[2][59]]
	ground[5]=2
	ground[6]=[539|(255<<10),255|(539<<10)]
	var parts:=Wire.fragment(Wire.world(frame),room.tick)
	parts.reverse()
	var a:=feed(Link.new().receiver,parts,-1,"sandbox")
	parts.reverse()
	var b:=feed(Link.new().receiver,parts,-1,"sandbox")
	check(parts.size()>1 and parts.all(func(p):return p.size()<=1150),"large sandbox remains MTU safe")
	check(not a.is_empty() and a==b,"both clients reassemble the expanded sandbox in either order")
	if a.is_empty():return
	var rows:Array=a.ground[6]
	check(rows.size()==2 and (int(rows[0])&Ground.SLOT_MASK)==539 and (int(rows[0])>>Ground.SLOT_BITS)==255
		and (int(rows[1])&Ground.SLOT_MASK)==255 and (int(rows[1])>>Ground.SLOT_BITS)==539,"high rifle IDs survive both directions")
	check(a.ground[2].map(func(v):return int(v)>>36)==[0,31,32,59],"boat IDs survive gaps")
	for invalid in [568|(255<<10),255|(568<<10)]:
		var broken:=a.duplicate(true)
		broken.ground[6][0]=invalid
		check(not Wire.valid_world(broken,room.tick,"sandbox"),"out-of-roster contact")
	var duplicate:=a.duplicate(true)
	duplicate.ground[2][2]=duplicate.ground[2][1]
	check(not Wire.valid_world(duplicate,room.tick,"sandbox"),"duplicate boat ID")

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for mode in ["fleet","air"]: exercise(mode)
	expanded_contact()
	print("NET FRAGMENTS ",checks-failures," / ",checks)
	quit(int(failures>0))
