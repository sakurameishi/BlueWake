extends SceneTree
const Rules=preload("res://battle_rules.gd")
const Plan=preload("res://sandbox_plan.gd")
const Room=preload("res://sandbox_match.gd")
const Wire=preload("res://net_protocol.gd")
const Game=preload("res://game.gd")
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func config(data:String):
	var file:=FileAccess.open("user://test-presets.ini",FileAccess.WRITE)
	file.store_string(data)
	file.close()
	return Rules.new("user://test-presets.ini")

func run():
	var plan:=Plan.defaults()
	check(Plan.decode(JSON.stringify(plan))==plan and Plan.unpack(Plan.pack(plan))==plan,"legacy plans")
	var custom=config("[campaign]\nus_reserves=7\njp_reserves=-1\n[sandbox_us]\nreserves=0\nwave=24\nsherman=1\npershing=4\nm16=5\n[sandbox_jp]\nreserves=98\nwave=0\nchi_ha=1\nha_go=1\ntk94=1\nta_se=13\n")
	var updated:Dictionary=custom.defaults()
	check(custom.campaign(false)==8 and custom.campaign(true)==0,"finite and unlimited campaign")
	check(updated.teams[0].lives==1 and updated.teams[1].lives==99,"reserves exclude first sortie")
	check(updated.teams[0].wave==24 and updated.teams[1].wave==0,"wave rules")
	check(updated.teams[0].mix==[1,4,5] and updated.teams[1].mix==[1,1,1,13],"per-model defaults")
	check(Plan.unpack(Plan.pack(updated))==updated and Plan.decode(JSON.stringify(updated))==updated,"roundtrip")
	var untouched=config("[sandbox_us]\nreserves=\nwave=\nm16=\n[sandbox_jp]\nreserves=\n")
	check(untouched.apply(updated)==updated,"blank server defers to host")
	var changed=config("[sandbox_us]\nreserves=5\nwave=15\npershing=2\n[sandbox_jp]\nreserves=-1\n")
	var server:Dictionary=changed.apply(updated)
	check(server.teams[0].mix==[1,2,5] and server.teams[0].tank==8 and server.teams[1].lives==0,"server override is partial")
	check(server.teams[0].lives==6 and updated.teams[0].lives==1,"host plan stays original")
	var p:=Plan.defaults()
	p.teams[0].mix=[0,0,10]
	var packed:=Plan.pack(p)
	check(Plan.unpack(packed)==p and Wire.small(["join","sandbox",0,"f".repeat(64),packed]).size()<512,"asymmetrical mix fits join")
	for i in range(packed.size()-7,packed.size()):
		var bad:=packed.duplicate()
		bad[i]=17
		check(Plan.unpack(bad).is_empty(),"bad model quantity")
	var room=Room.new(server)
	for side in 2:
		var counted:=[0,0,0] if side==0 else [0,0,0,0]
		for u in room.ground.units:
			if u.team==side and u.kind==1:counted[Plan.Armor.ROSTERS[side].find(u.vehicle)]+=1
		check(counted==server.teams[side].mix,"spawn exact AI counts")
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.rules=custom
	g.restart(false)
	check(g.reserves==7,"campaign configuration applied")
	g.mode="reserve"
	g.replace_aircraft()
	check(g.reserves==6,"one replacement")
	g.japanese=true
	g.restart(false)
	g.mode="reserve"
	g.replace_aircraft()
	check(g.mode=="flying" and g.reserves==-1,"unlimited")
	g.restart(false,true)
	var editor=g.editor
	editor.plan=plan.duplicate(true)
	editor.open()
	editor.set_page(1)
	editor._click(editor._buttons.mix02.get_center()+Vector2(148,0))
	editor._click(editor._buttons.mix13.get_center()+Vector2(59,0))
	check(editor.page==1,"vehicle controls keep the roster visible")
	check(editor.plan.teams[0].tank==11 and editor.plan.teams[1].tank==6,"independent model adjustment")
	check(Plan.unpack(Plan.pack(editor.plan))==editor.plan,"edited army survives transport")
	editor._adjust("tank0",1)
	check(not editor.plan.teams[0].has("mix") and editor.plan.teams[0].tank==12,"auto lineup after total edit")
	g.ui.queue_redraw()
	await process_frame
	await process_frame
	g.queue_free()
	await process_frame
	print("BATTLE RULES ",checks-failures," / ",checks)
	quit(int(failures>0))
