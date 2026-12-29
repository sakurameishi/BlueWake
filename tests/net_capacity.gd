extends SceneTree
# Saturate each side of both arenas. Require the vacancy to be covered by
# a bot before letting a replacement connection take the relinquished slot.
const Link=preload("res://net_link.gd")
var address:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
var password:=OS.get_environment("BLUEWAKE_PASSWORD")
var peers:=[]
var worlds:={}
var start:=0
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or password.is_empty():
		quit(2)
		return
	Engine.max_fps=65
	call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",what)

func connect_seat(i:int):
	peers[i].open(address,password,"fleet" if i%2==0 else "air",0)

func humans(i:int)->int:
	if not worlds.has(i): return -1
	return worlds[i].planes.filter(func(a):return not a.bot).size()

func pump():
	await process_frame
	for i in peers.size():
		var net=peers[i]
		net.poll()
		if net.frames.is_empty(): continue
		var world=net.frames.pop_back()
		net.events.clear()
		worlds[i]=world
		var r=world.planes[net.slot-1]
		net.send([0,0,r.gen,0,0.12,1,0,0,0,1,0,1,1,0,0,0,0,0,r.load,1,0])

func run():
	for i in 18: peers.append(Link.new())
	for i in 16: connect_seat(i)
	start=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<8000:
		await pump()
		if worlds.size()==16 and range(16).all(func(i):return humans(i)==8): break
	for k in 2:
		var ids:=[]
		for j in 8:
			var i:=j*2+k
			check(humans(i)==8 and peers[i].reason.is_empty(),"full room sync "+str(i))
			ids.append(peers[i].slot)
		ids.sort()
		check(ids==range(1,9),"unique slots")
		connect_seat(16+k)
	start=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<5000:
		await pump()
		if peers[16].reason!="" and peers[17].reason!="": break
	var old:=[]
	for k in 2:
		check(peers[16+k].reason.contains("满员") and not worlds.has(16+k),"room cap")
		old.append(peers[k].slot)
		peers[k].close()
	start=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<11000:
		await pump()
		if humans(2)==7 and humans(3)==7: break
	for k in 2:
		check(humans(2+k)==7,"AI takeover")
		connect_seat(16+k)
	start=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<7000:
		await pump()
		if humans(16)==8 and humans(17)==8: break
	for k in 2:
		check(humans(16+k)==8 and peers[16+k].slot==old[k],"new player inherits vacancy")
	for p in peers: p.close()
	print("NET CAPACITY ",checks-failures," / ",checks)
	quit(int(failures>0))
