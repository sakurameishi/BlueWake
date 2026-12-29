extends SceneTree
const Policy=preload("res://hint_policy.gd")
var checks:=0
var failures:=0

class Bindings:
	var chart:="O"
	func hint(id:String)->String:
		return chart if id=="chart" else ("K" if id=="order4" else "未绑定")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		print("FAIL ",label)
		failures+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	var game={"headless":true,"mode":"hangar","previous_mode":"hangar","practice":false,"keys":Bindings.new()}
	var hints=Policy.new(game)
	check(hints.visible and hints.played==0,"initial hangar")
	for n in 5:
		hints.begin(true)
		check(hints.visible and hints.played==n,"training does not count")
		hints.begin(false)
		check(hints.visible and hints.played==n+1,"first five sorties")
		check(hints.command(4)=="O → K" and hints.command(5)=="","bound and unbound orders")
	var saved=hints.snapshot()
	hints=Policy.new(game)
	hints.restore(saved)
	hints.begin(false)
	check(not hints.visible and hints.prefix("chart").is_empty() and hints.command(4).is_empty(),"hidden after restart")
	hints.begin(true)
	check(hints.visible,"training is always visible")
	hints.begin(false)
	check(not hints.visible,"training never renews ordinary hints")
	game.mode="controls"
	game.previous_mode="hangar"
	game.keys.chart="Tab"
	hints.changed()
	hints.changed()
	check(hints.pending and hints.command(4)=="Tab → K","remap in hangar")
	saved=hints.snapshot()
	hints=Policy.new(game)
	hints.restore(saved)
	hints.begin(true)
	check(hints.pending and hints.visible,"pending survives restart and training")
	hints.begin(false)
	check(hints.visible and not hints.pending,"one new sortie")
	hints.begin(false)
	check(not hints.visible,"no second sortie")
	game.previous_mode="pause"
	hints.changed()
	check(hints.visible and not hints.pending,"restore current mission")
	hints.begin(false)
	check(not hints.visible,"pause edits expire at end of sortie")
	game.previous_mode="flying"
	game.keys.chart="未绑定"
	hints.changed()
	check(hints.visible and hints.command(4)=="" and hints.prefix("chart")=="","never suggest an unbound action")
	saved.set_value("briefing","sorties","broken")
	saved.set_value("briefing","next",1)
	hints.restore(saved)
	check(hints.played==0 and hints.visible and not hints.pending,"bad save fallback")
	print("HINT POLICY ",checks-failures," / ",checks)
	quit(int(failures>0))
