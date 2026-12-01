extends "res://../tests/trellis_layout_test.gd"
const Slots=preload("res://layout/trellis_slots.gd")
const Planting=preload("res://presentation/trellis_crops.gd")

func point_root(id: String) -> Vector2:
	return scene.camera.unproject_position(scene.trellis_crops.body.to_global(Slots.slots(scene.courtyard_plan)[id]+Vector3.UP*.045))

func tap(point: Vector2) -> void:
	var hover:=InputEventMouseMotion.new();hover.position=point;hover.window_id=root.get_window_id()
	root.push_input(hover,true);await frames()
	await mouse(point,true);await mouse(point,false)

func petal(id: String) -> void:
	while scene.field_menu._opening: await process_frame
	var button: Control=scene.field_menu.cards.get_node(id)
	await tap(button.global_position+button.center)

func root_action(id: String,action: String,crop: String="luffa") -> void:
	while scene.field_menu.veil.visible: await process_frame
	await tap(point_root(id))
	expect(scene.field_menu.active,"Root click opens action menu: "+id)
	if not scene.field_menu.active: return
	await petal(action)
	if action=="sow":
		expect(scene.field_menu.cards.has_node("luffa") and scene.field_menu.cards.has_node("cowpea") and scene.field_menu.cards.has_node("hyacinth_bean") and not scene.field_menu.cards.has_node("greens"),"Frame offers three climbing seeds")
		await petal(crop)
		while scene.field_menu.veil.visible: await process_frame
		await tap(point_root(id));scene._cancel_tool();await frames()

func fruit_point(id: String) -> Vector2:
	var mesh: MeshInstance3D=scene.trellis_crops.crops.get_node(id+"/Fruit")
	var points: PackedVector3Array=mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i: int in range(0,points.size()-2,3):
		var point: Vector2=scene.camera.unproject_position(mesh.to_global((points[i]+points[i+1]+points[i+2])/3.0))
		if scene._farm_hit(point).get("cell","")==id: return point
	return Vector2.INF

func crop_views(id: String,label: String) -> void:
	var previous_view: Vector3=scene.camera.view
	var previous_point: Vector3=scene.camera.focus_point
	scene.camera.focus_point=scene.courtyard_plan.anchors.trellis+Vector3.UP*1.1
	for angle: float in [105.0,285.0]:
		scene.camera.view=Vector3(angle,18,7);scene.camera._apply_pose();await frames(8)
		await shot("%s-side-%d"%[label,int(angle)])
	scene.camera.focus_point=scene.trellis_crops.body.to_global(Slots.slots(scene.courtyard_plan)[id])+Vector3.UP*1.2
	scene.camera.view=Vector3(105,12,2.7);scene.camera._apply_pose();await frames(8)
	await shot("%s-root-close"%label)
	scene.camera.view=previous_view;scene.camera.focus_point=previous_point;scene.camera._apply_pose();await frames()

func _run() -> void:
	root.size=Vector2i(1600,900)
	folder=ProjectSettings.globalize_path("res://../.local/verification/trellis-planting-%d"%Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(folder);print("EVIDENCE "+folder)
	var plan:=Plan.new()
	var construction: Dictionary=plan.construction.duplicate(true)
	construction.land=[[-4,5,5,5],[0,5,4,5],[-4,9,5,4],[0,9,4,4]]
	construction.flocks.hen.count=0
	plan.apply_construction(construction)
	if Plan.from_snapshot(plan.snapshot())==null: expect(false,"Expanded planting land is valid");quit(1);return
	scene=load("res://scenes/main.tscn").instantiate();scene.name="FarmExperience";scene.courtyard_plan=plan
	scene.store=Store.new(folder.path_join("farm"));scene.settings_store=Settings.new(folder.path_join("settings"))
	scene.clock=func() -> float: return now
	root.add_child(scene);current_scene=scene;await frames(8)
	while not scene._loaded or scene.camera.is_transitioning(): await frames()
	scene.atmosphere.set_preview_hour(11)
	var left: String="";var right: String="";var third: String=""
	for id: String in Slots.placements(scene.courtyard_plan):
		if Slots.placements(scene.courtyard_plan)[id].side<0 and left.is_empty(): left=id
		if Slots.placements(scene.courtyard_plan)[id].side>0 and right.is_empty(): right=id
	for id: String in Slots.placements(scene.courtyard_plan):
		if id!=left and id!=right: third=id;break
	expect(not left.is_empty() and not right.is_empty() and not third.is_empty(),"Both sides offer real root positions")
	if left.is_empty() or right.is_empty() or third.is_empty(): await finish();return
	await tap(point_root(left))
	while scene.camera.is_transitioning(): await frames()
	expect(scene.selected_field==Planting.INDEX and scene.camera.focused,"Click root focuses rack")
	var hover:=InputEventMouseMotion.new();hover.position=point_root(left);hover.window_id=root.get_window_id();root.push_input(hover,true);await frames()
	await shot("focused-root-range")
	await root_action(left,"sow","luffa")
	await root_action(right,"sow","cowpea")
	await root_action(third,"sow","hyacinth_bean")
	expect(scene.farm_state.get_cell("trellis",left).crop_id=="luffa" and scene.farm_state.get_cell("trellis",right).crop_id=="cowpea" and scene.farm_state.get_cell("trellis",third).crop_id=="hyacinth_bean","Menus sow all three vines across both sides")
	await root_action(left,"water")
	expect(scene.farm_state.get_cell("trellis",left).watered,"Root waters first cycle")
	var before: Dictionary=scene.farm_state.snapshot()
	scene._begin_construction("trellis");await create_timer(.5).timeout
	var builder: Node=scene.island_builder
	builder._values.width.value=.8
	expect(builder._confirm.disabled and builder.issue().contains("作物"),"Narrow preview protects planted side")
	expect(scene.farm_state.snapshot()==before,"Rejected preview keeps growth state")
	builder.cancel_draft();builder.finish();await frames()
	now+=3600;scene.settle_farm();await frames()
	scene._focus_field(Planting.INDEX)
	while scene.camera.is_transitioning(): await frames()
	expect(scene.farm_state.get_cell("trellis",left).stage=="mature","Watered first cycle matures after one hour")
	await shot("mature-vines")
	await crop_views(left,"luffa")
	var fruit: Vector2=fruit_point(left)
	expect(fruit!=Vector2.INF,"Visible fruit selects its root")
	if fruit==Vector2.INF: await finish();return
	await tap(fruit);expect(scene.field_menu.active,"Fruit opens action menu")
	if scene.field_menu.active: await petal("harvest")
	expect(scene.farm_state.get_cell("trellis",left).stage=="regrowing" and scene.farm_state.snapshot().inventory.luffa==1,"First harvest retains adult vine")
	await root_action(left,"water")
	now+=1920;scene.settle_farm();await frames()
	expect(scene.farm_state.get_cell("trellis",left).stage=="mature","Watered second cycle matures")
	expect(scene.farm_state.get_cell("trellis",third).stage=="mature","Hyacinth bean reaches distinct mature display")
	await crop_views(third,"hyacinth")
	await crop_views(right,"cowpea")
	await root_action(left,"harvest")
	expect(scene.farm_state.get_cell("trellis",left).harvests==2 and scene.farm_state.snapshot().inventory.luffa==2,"Second harvest retains vine")
	now+=2400;scene.settle_farm();await frames()
	await root_action(left,"harvest")
	expect(scene.farm_state.get_cell("trellis",left).crop_id.is_empty() and scene.farm_state.snapshot().inventory.luffa==3,"Third harvest clears root and awards one portion")
	var saved: Dictionary=scene.farm_state.snapshot();var path: String=scene.store.directory
	root.remove_child(scene);scene.free();await frames()
	scene=load("res://scenes/main.tscn").instantiate();scene.name="FarmExperience"
	scene.store=Store.new(path);scene.settings_store=Settings.new(folder.path_join("settings"));scene.clock=func() -> float: return now
	root.add_child(scene);current_scene=scene;await frames(8)
	expect(scene.farm_state.snapshot().fields==saved.fields and scene.farm_state.snapshot().inventory==saved.inventory,"Reopen retains vines, rounds and basket")
	scene._focus_field(Planting.INDEX)
	while scene.camera.is_transitioning(): await frames()
	scene.atmosphere.set_preview_hour(22);root.size=Vector2i(960,640);await frames()
	expect(scene.farm_state.get_cell("trellis",right).crop_id=="cowpea","Night and small window retain other vine")
	await root_action(right,"harvest")
	expect(scene.farm_state.snapshot().inventory.cowpea==1,"Small window night root accepts a real harvest")
	await shot("small-night-vines")
	await finish()
