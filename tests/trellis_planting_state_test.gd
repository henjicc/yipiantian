extends SceneTree
const Farm=preload("res://farm/farm_state.gd")
const Plan=preload("res://layout/courtyard_plan.gd")
const Construction=preload("res://layout/island_construction.gd")
const Slots=preload("res://layout/trellis_slots.gd")
const Store=preload("res://farm/farm_store.gd")
const Decorations=preload("res://farm/decoration_state.gd")
const RackEdit=preload("res://scenes/procedural_lab/railing_edit.gd")
var checks: int=0
var failures: Array[String]=[]

func expect(value: bool,label: String) -> void:
	checks+=1
	if not value: failures.append(label);push_error(label)

func _initialize() -> void:
	var farm:=Farm.new(1000)
	var plan:=Plan.new()
	var places: Dictionary=Slots.placements(plan)
	var left: String=""
	var right: String=""
	for id: String in places:
		if places[id].side<0 and left.is_empty(): left=id
		if places[id].side>0 and right.is_empty(): right=id
	expect(farm.cell_ids("trellis").size()==8 and not left.is_empty() and not right.is_empty(),"Default bamboo bays have two rooted sides")
	var before: Dictionary=farm.snapshot()
	expect(not farm.sow("field_01","cell_01","luffa",1000).ok,"Climber requires a frame")
	expect(not farm.sow("trellis",left,"greens",1000).ok and farm.snapshot()==before,"Ground crop cannot occupy a rack")
	expect(farm.sow("trellis",left,"luffa",1000).ok,"Sow luffa")
	expect(farm.sow("trellis",right,"cowpea",1000).ok,"Sow yardlong bean on other side")
	expect(farm.water("trellis",left,1000).ok,"Water current fruit cycle")
	before=farm.snapshot()
	expect(not farm.water("trellis",left,1000).ok and farm.snapshot()==before,"Water is once per cycle")
	var paths: Array=Construction.trellis_runs(plan)
	paths.append({"points":[[3.0,0.0],[4.0,0.0]],"closed":false})
	plan.construction.trellis_paths=paths
	plan=Plan.from_snapshot(plan.snapshot())
	expect(plan!=null and farm.apply_layout(plan.snapshot(),1100).ok,"Independent route adds cells without losing occupied bays")
	expect(farm.get_cell("trellis",left).watered and farm.get_cell("trellis",right).crop_id=="cowpea","Route extension retains crop identity")
	var reversed_paths: Array=paths.duplicate(true)
	reversed_paths[0].points.reverse()
	plan.construction.trellis_paths=reversed_paths
	plan=Plan.from_snapshot(plan.snapshot())
	expect(plan!=null and farm.apply_layout(plan.snapshot(),1100).ok and farm.get_cell("trellis",left).watered,"Drawing from opposite endpoint retains the same rooted side")
	var shifted:=Plan.from_snapshot(plan.snapshot())
	var shifted_parameters: Array=Construction.trellis_parameters(shifted)
	shifted_parameters[3]-=.05;shifted_parameters[4]+=.05;shifted_parameters[5]=15.0
	shifted.construction.trellis=shifted_parameters
	shifted=Plan.from_snapshot(shifted.snapshot())
	expect(shifted!=null and farm.apply_layout(shifted.snapshot(),1100).ok and farm.get_cell("trellis",left).watered,"Moving and rotating fitted routes preserve local root identity")
	before=farm.snapshot()
	plan.construction.trellis_paths=[paths[-1]]
	plan=Plan.from_snapshot(plan.snapshot())
	expect(plan!=null and not farm.apply_layout(plan.snapshot(),1100).ok and farm.snapshot()==before,"Deleting occupied bays is atomic")
	plan=Plan.from_snapshot(before.layout)
	var resized: Array=Construction.trellis_parameters(plan)
	resized[1]=.8
	plan.construction.trellis=resized
	plan=Plan.from_snapshot(plan.snapshot())
	expect(plan!=null and not farm.apply_layout(plan.snapshot(),1100).ok,"Narrowing protects occupied opposite side")
	var restored:=Farm.new()
	expect(restored.restore_snapshot(before),"Current schema accepts route crops")
	restored.settle(4600)
	expect(restored.get_cell("trellis",left).stage=="mature","First luffa cycle matures")
	expect(restored.harvest("trellis",left,4600).ok,"First harvest succeeds")
	expect(restored.get_cell("trellis",left).stage=="regrowing" and restored.get_cell("trellis",left).harvests==1,"Vine remains and regrows")
	before=restored.snapshot()
	expect(not restored.harvest("trellis",left,4600).ok and restored.snapshot()==before,"Immediate repeated harvest grants nothing")
	expect(restored.water("trellis",left,4600).ok,"Second cycle can be watered")
	restored.settle(7000)
	expect(restored.get_cell("trellis",left).stage=="mature","Second cycle matures")
	expect(restored.harvest("trellis",left,7000).ok and restored.get_cell("trellis",left).harvests==2,"Second harvest keeps vine")
	restored.settle(9400)
	expect(restored.harvest("trellis",left,9400).ok and restored.get_cell("trellis",left).crop_id.is_empty(),"Third harvest clears root")
	expect(restored.snapshot().inventory.luffa==3,"Three harvests grant exactly three luffa")
	for crop: String in ["cowpea","hyacinth_bean"]:
		var cycle:=Farm.new(1000)
		var rule: Dictionary=Farm.Crops.definition(crop)
		expect(cycle.sow("trellis",left,crop,1000).ok and cycle.water("trellis",left,1000).ok,"Sow and water "+crop)
		var first_due: float=1000+rule.duration_seconds*.8
		cycle.settle(first_due)
		expect(cycle.get_cell("trellis",left).stage=="mature","First cycle timing "+crop)
		expect(cycle.harvest("trellis",left,first_due).ok,"First harvest "+crop)
		cycle.settle(first_due+rule.regrowth_seconds*10)
		expect(cycle.get_cell("trellis",left).harvests==1 and cycle.snapshot().inventory[crop]==1,"Offline time cannot auto harvest a later cycle "+crop)
		expect(cycle.harvest("trellis",left,first_due+rule.regrowth_seconds*10).ok,"Second harvest "+crop)
		var third_due: float=first_due+rule.regrowth_seconds*11
		cycle.settle(third_due)
		expect(cycle.harvest("trellis",left,third_due).ok and cycle.snapshot().inventory[crop]==3 and cycle.get_cell("trellis",left).crop_id.is_empty(),"Third harvest clears "+crop)
	var loop_stroke: Array=[]
	for i: int in 17:
		var angle: float=TAU*i/16.0
		loop_stroke.append([cos(angle)*3.0,sin(angle)*3.0])
	var loop: Dictionary=RackEdit.draw([],loop_stroke,1.2,"rack",.93,true)
	expect(not loop.has("error") and loop.paths[0].closed,"Closed bamboo stroke fits shared corner posts")
	if not loop.has("error"):
		var second: Dictionary=RackEdit.draw(loop.paths,[[8,0],[9,1],[10,2]],1.2,"rack",.93,true)
		expect(not second.has("error") and second.paths.size()==2,"Separated bamboo route remains independent")
		if not second.has("error"):
			var shaped:=Plan.new();shaped.construction.trellis_paths=second.paths
			expect(Plan.from_snapshot(shaped.snapshot())!=null,"Closed and separate fitted routes survive farm layout validation")
	var narrow:=Plan.new()
	var narrow_parameters: Array=Construction.trellis_parameters(narrow);narrow_parameters[1]=.8
	narrow.construction.trellis=narrow_parameters
	narrow=Plan.from_snapshot(narrow.snapshot())
	var narrow_ids: Array=Slots.slots(narrow).keys();narrow_ids.sort()
	var backward: Array=Construction.trellis_runs(narrow).duplicate(true)
	backward[0].points.reverse();narrow.construction.trellis_paths=backward
	narrow=Plan.from_snapshot(narrow.snapshot())
	var backward_ids: Array=Slots.slots(narrow).keys();backward_ids.sort()
	expect(narrow_ids==backward_ids,"Single-side narrow roots keep identity when drawing direction reverses")
	var folder: String=ProjectSettings.globalize_path("res://../.local/verification/trellis-state-%d"%Time.get_ticks_usec())
	var store:=Store.new(folder);store.load_state()
	expect(store.save(restored.snapshot(),Decorations.new().snapshot()).ok,"Save route and fruit cycles")
	var reopened: Dictionary=Store.new(folder).load_state()
	expect(reopened.ok and reopened.farm.fields==restored.snapshot().fields and reopened.farm.inventory==restored.snapshot().inventory and reopened.farm.layout.construction.trellis_paths.size()==2,"Reopen preserves route crops and inventory")
	var corrupt: Dictionary=restored.snapshot();corrupt.fields.trellis.cells[right].crop_id="greens"
	expect(not restored.restore_snapshot(corrupt),"Reject wrong-support crop in saved slot")
	print("TRELLIS_PLANTING_STATE checks=%d failures=%d"%[checks,failures.size()])
	quit(0 if failures.is_empty() else 1)
