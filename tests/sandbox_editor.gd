extends SceneTree
# Exercise the actual panel, input bindings, chart and persisted plans.
# Record launch requests locally so the tests never contact a server.
const Editor=preload("res://sandbox_editor.gd")
const Plan=preload("res://sandbox_plan.gd")
const Dashboard=preload("res://panel.gd")
const Bindings=preload("res://bindings.gd")
var mode:="sandbox"
var f:=true
var pilot:={"cursor":0,"menu_active":true}
var headless:=true
var japanese:=false
var keys
var editor
var online
var ui
var launched:=[]
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(test:bool,note:String):
	checks+=1
	if not test:
		print("FAIL ",note)
		failed+=1

func capture():pass

func solo(plan:Dictionary,team:int):
	launched=["solo",team,plan]

func open_sandbox(plan:Dictionary,team:int,host:bool):
	launched=["host" if host else "join",team,plan]

func key(code:Key):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=true
	editor.event(ev)

func pad(code:JoyButton):
	var ev:=InputEventJoypadButton.new()
	ev.button_index=code
	ev.pressed=true
	editor.event(ev)

func click(pt:Vector2,button:=MOUSE_BUTTON_LEFT):
	var ev:=InputEventMouseButton.new()
	ev.position=pt
	ev.button_index=button
	ev.pressed=true
	editor.event(ev)
	ev.pressed=false
	editor.event(ev)

func pick(id:String,offset:=0):
	if not editor._buttons.has(id):
		check(false,"missing control "+id)
		return
	var r:Rect2=editor._buttons[id]
	click(r.get_center()+Vector2(offset,0))

func render():
	var draws:int=ui.draws
	ui.queue_redraw()
	await process_frame
	await process_frame
	check(ui.draws>draws,"panel redrawn")
	var rects:=[]
	for id in editor._buttons:
		var r:Rect2=editor._buttons[id]
		if id.begins_with("mix"):
			check(editor.page==1 and editor.plan.map!="sea" and editor.chart.AREA.encloses(r),"vehicle row fits the replacement panel "+id)
		else:
			check(Rect2(0,0,1440,810).encloses(r) and not r.intersects(editor.chart.AREA),"control fits design canvas "+id)
		for other in rects:
			if r.intersects(other):check(false,"overlap at "+id)
		rects.append(r)
	for a in editor.chart._targets:
		var p:Vector2=a[0].get_center()
		check(editor.chart.AREA.has_point(p) and editor.chart.pick(editor,p)==a[1],"selectable map marker "+str(a[1]))

func run():
	online=self
	keys=Bindings.new(self)
	editor=Editor.new(self,"user://test_editor_"+str(Time.get_ticks_usec()))
	editor.open()
	ui=Dashboard.new()
	ui.g=self
	root.add_child(ui)
	await render()
	for i in 5:
		pick("mode"+str(i))
		check(editor.plan.mode==Plan.MODES[i] and Plan.issue(editor.plan).is_empty(),"mode "+str(i))
		await render()
	pick("mode0")
	pick("map",235)
	check(editor.plan.map=="okinawa","change theatre")
	pick("goal",-20)
	check(editor.plan.goal==5,"reduce target")
	pick("minutes",235)
	key(KEY_HOME)
	check(editor.plan.minutes==0,"unlimited time")
	key(KEY_END)
	check(editor.plan.minutes==60,"maximum time")
	key(KEY_TAB)
	check(editor.page==1,"keyboard tab")
	pad(JOY_BUTTON_DPAD_RIGHT)
	check(editor.plan.teams[0].fighter==4,"pad adjust")
	pad(JOY_BUTTON_A)
	key(KEY_END)
	check(editor.plan.teams[1].fighter==6,"pad changes column and honours air cap")
	await render()
	for i in 2:
		var t:Dictionary=editor.plan.teams[i]
		for k in Editor.BRANCHES:
			var id:String=k+str(i)
			editor._adjust(id,-2)
			check(t[k]==(1 if k=="carrier" else 0),"minimum "+id)
			editor._adjust(id,2)
			check(t[k]==(8-t.bomber if k=="fighter" else 8-t.fighter if k=="bomber" else Plan.CAPS[k]),"maximum "+id)
		pick("rifle"+str(i))
		check(t.rifle==128,"strength scale")
		pick("rifle"+str(i),-65)
		check(t.rifle==127,"decrement strength")
		click(editor._buttons["rifle"+str(i)].get_center(),MOUSE_BUTTON_WHEEL_UP)
		check(t.rifle==128,"wheel")
	pick("tab2")
	for code in ["okinawa","iwo"]:
		editor.plan.map=code
		for side in 2:
			pick("side",-128 if side==0 else 128)
			check(editor.side==side,"edit force")
			var t:Dictionary=editor.plan.teams[side]
			for group in ["station","beach","route","post"]:
				if group=="beach" and side==1:continue
				pick(group,-140)
				await render()
				var values:={}
				for a in editor.chart._targets:
					var data:Array=a[1]
					if data[0]!=("post" if group=="route" else group):continue
					if group=="station" and data[2]!=side:continue
					click(a[0].get_center())
					var old:int=data[1]
					values[old]=true
					check((editor.post if group=="post" else t[group])==old,"map selection "+group)
				check(values.size()==(9 if group in ["route","post"] else 3),"all alternatives "+group)
			var previous:int=t.garrison[editor.post]
			pick("weight",235)
			check(t.garrison[editor.post]==previous+1,"change garrison")
	pick("tab3")
	await render()
	for i in Editor.FILES:
		pick("save"+str(i))
		check(editor._slots[i]==editor.plan,"persist slot "+str(i))
	await render()
	var saved:Dictionary=editor.plan.duplicate(true)
	editor.plan.minutes=26
	pick("save2")
	check(editor._slots[2]==saved,"overwrite requires confirmation")
	pick("save2")
	check(editor._slots[2]==editor.plan,"confirmed replacement")
	pick("load1")
	check(editor.plan.minutes==26,"load requires confirmation")
	pick("load1")
	check(editor.plan==saved and editor.page==0,"restore complete plan")
	pick("seat",111)
	for id in ["solo","host","join"]:
		pick(id)
		check(launched==[id,1,saved],"launch path "+id)
		launched[2].minutes=10
		check(editor.plan==saved,"launch uses isolated copy")
	pick("mode2")
	pick("tab1")
	await render()
	check(not editor._buttons.has("tank0"),"no ground controls on the open sea")
	pick("tab2")
	await render()
	pick("tab3")
	pick("reset")
	key(KEY_ESCAPE)
	check(editor.plan.mode=="fleet" and editor._prompt.is_empty(),"cancel reset")
	pick("reset")
	pick("reset")
	check(editor.plan==Plan.defaults(),"restore defaults")
	editor.plan.teams[0].rifle=0
	editor.plan.teams[0].tank=0
	launched=[]
	pick("solo")
	check(launched.is_empty() and editor._alert,"cannot launch impossible landing")
	ui.queue_free()
	await process_frame
	print("SANDBOX EDITOR ",checks-failed," / ",checks)
	quit(int(failed>0))
