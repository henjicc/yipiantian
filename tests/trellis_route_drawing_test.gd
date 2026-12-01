extends "res://../tests/trellis_layout_test.gd"
const Slots=preload("res://layout/trellis_slots.gd")

func _run() -> void:
	root.size=Vector2i(1600,900)
	folder=ProjectSettings.globalize_path("res://../.local/verification/trellis-route-%d"%Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(folder)
	var plan:=Plan.new()
	var data: Dictionary=plan.construction.duplicate(true)
	data.land=[[-4,5,5,5],[0,5,4,5],[-4,9,5,4],[0,9,4,4]]
	data.flocks.hen.count=0
	plan.apply_construction(data)
	scene=load("res://scenes/main.tscn").instantiate();scene.name="FarmExperience";scene.courtyard_plan=plan
	scene.store=Store.new(folder.path_join("farm"));scene.settings_store=Settings.new(folder.path_join("settings"));scene.clock=func() -> float: return now
	root.add_child(scene);current_scene=scene;await frames(8)
	scene._begin_construction("trellis");await create_timer(.5).timeout
	var builder: Node=scene.island_builder
	builder._values.length.value=2.4;builder._values.width.value=.8
	await drag(builder.candidate.anchors.trellis,Vector3(-.8,.13,8.05))
	if not await ready_draft(): await finish();return
	if not await apply(): await finish();return
	var original: Dictionary=Slots.slots(scene.courtyard_plan)
	builder.finish();await frames()
	scene._begin_construction("trellis");await create_timer(.5).timeout
	await click(builder._trellis_buttons.draw)
	var run: Dictionary=Construction.trellis_runs(builder.candidate)[0]
	var tip: Array=run.points[-1]
	var pose: Transform3D=Construction.trellis_pose(builder.candidate)
	var start: Vector3=pose*Vector3(tip[0],.1,tip[1])
	var end: Vector3=pose*Vector3(tip[0]-.25,.1,tip[1]+1.2)
	await drag(start,end)
	expect(builder.draft.construction.trellis_paths.size()==1 and builder.draft.construction.trellis_paths[0].points.size()>run.points.size(),"Mouse stroke continues the fitted route")
	if not await ready_draft(): await finish();return
	var mesh_id: int=builder.trellis_preview.structure.get_instance_id()
	await click(builder._trellis_buttons.erase);await click(builder._trellis_buttons.draw)
	expect(builder.trellis_preview.structure.get_instance_id()==mesh_id,"Switching route tools reuses unchanged bamboo geometry")
	expect(scene.farm_state.snapshot().layout.construction.trellis_paths.is_empty(),"Drawing preview leaves confirmed route unchanged")
	if not await apply(): await finish();return
	expect(not scene.courtyard_plan.construction.trellis_paths.is_empty() and Slots.slots(scene.courtyard_plan).size()>original.size(),"Confirmed route adds planted bays")
	await finish()
