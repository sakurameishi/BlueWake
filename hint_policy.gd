extends RefCounted
# A sortie begins when the mission starts, not on each takeoff or respawn.
const INITIAL_SORTIES:=5
const PATH:="user://hints.cfg"
var g
var visible:=true
var played:=0
var pending:=false

func _init(game):
	g=game
	if g.headless:return
	var cfg:=ConfigFile.new()
	if cfg.load(PATH)==OK:restore(cfg)

func restore(cfg:ConfigFile):
	var count=cfg.get_value("briefing","sorties",0)
	var next=cfg.get_value("briefing","next",false)
	played=clampi(count,0,INITIAL_SORTIES) if count is int else 0
	pending=next if next is bool else false
	visible=played<INITIAL_SORTIES or pending

func snapshot()->ConfigFile:
	var cfg:=ConfigFile.new()
	cfg.set_value("briefing","sorties",played)
	cfg.set_value("briefing","next",pending)
	return cfg

func _save():
	if g.headless:return
	if snapshot().save(PATH)!=OK:
		push_warning("未能保存飞行提示进度，本次运行仍然有效。")

func begin(training:bool):
	if training:
		visible=true
		return
	visible=played<INITIAL_SORTIES or pending
	if not visible:return
	played=mini(played+1,INITIAL_SORTIES)
	pending=false
	_save()

func changed():
	var mode:String=g.previous_mode if g.mode=="controls" else g.mode
	visible=true
	if mode in ["flying","pause","chart"] and not g.practice:return
	pending=true
	_save()

# Omit unbound shortcuts from prompts. The settings screen still lists
# every action and its explicit unbound state.
func key(action:String)->String:
	if not visible:return ""
	var label:String=g.keys.hint(action)
	return "" if label=="未绑定" else label

func prefix(action:String)->String:
	var cap:=key(action)
	return "" if cap.is_empty() else cap+" "

func command(order:int)->String:
	var chart:=key("chart")
	var cap:=key("order"+str(order))
	return "" if chart.is_empty() or cap.is_empty() else chart+" → "+cap
