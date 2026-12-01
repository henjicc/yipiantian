extends "res://../tests/railing_drawing_test.gd"

func _run() -> void:
	# This suite measures construction, not already-baked disk reloads.
	preload("res://layout/component_bake.gd").enabled=false
	if "--responsiveness-only" in OS.get_cmdline_user_args():
		await check_responsiveness()
		return
	if "--timing-only" in OS.get_cmdline_user_args():
		for stroke: Array in [[[-2.7,0],[2.7,0]],[[-6,-5],[-2,-5],[2,0],[4,5],[6,5]]]:
			var plan: Dictionary=Kit.plan("耗时对照",{"stroke":stroke,"height":2.1},"rack")
			for full: bool in [false,true]:
				var start: int=Time.get_ticks_usec()
				var model: Node3D=Kit.build(plan,full)
				print("RACK_BUILD_TIMING full=%s points=%d ms=%.1f"%[full,plan.points.size(),(Time.get_ticks_usec()-start)/1000.0])
				model.free()
		quit()
		return
	check_fitting()
	if "--fit-only" in OS.get_cmdline_user_args():
		print("PATH_FITTING_TEST failures=%s"%JSON.stringify(failures))
		quit(0 if failures.is_empty() else 1)
		return
	root.size=Vector2i(3840,2160)
	output=ProjectSettings.globalize_path("res://../.local/verification/automatic-fitting")
	DirAccess.make_dir_recursive_absolute(output)
	var gentle: Array=[[-4,-2],[-1,-2],[2,-1],[4,.3]]
	var valid: Dictionary=Kit.plan("竹架画笔",{"stroke":gentle},"rack")
	expect(not valid.has("error"),"gentle bamboo turns are accepted")
	expect(not Kit.plan("急弯",{"stroke":[[-3,0],[0,0],[0,3]]},"rack").has("error"),"90 degree bamboo corner is automatically fitted")
	expect(Kit.plan("重叠",{"paths":[{"points":[[-3,0],[3,0]],"closed":false},{"points":[[-3,1],[3,1]],"closed":false}],"width":1.8},"rack").has("error"),"width is included in overlap rejection")
	var empty: Node3D=Kit.build(Kit.plan("清空",{"paths":[]},"rack"))
	expect(empty.get_child_count()==0,"empty rack edit does not restore a preset or create an invalid rope mesh")
	empty.free()
	var scene: Node3D=load("res://scenes/procedural_lab/component_lab.tscn").instantiate()
	root.add_child(scene)
	while scene.current_plan.is_empty() or scene.busy: await process_frame
	for kind_index: int in [0,1,2,3]:
		scene._select_kind(kind_index); await settled(scene)
		var key: String="length" if kind_index<2 else "height"
		var slider: HSlider=scene.controls[key]
		var rect: Rect2=slider.get_global_rect()
		var start := Vector2(rect.position.x+rect.size.x*.4,rect.get_center().y)
		var end := Vector2(rect.position.x+rect.size.x*.75,rect.get_center().y)
		var old_world: int=scene.world.get_instance_id()
		var camera_before: Transform3D=scene.camera.transform
		await mouse_motion(start); await mouse_button(true,start)
		await mouse_motion(end); await create_timer(.25).timeout
		expect(scene.world.get_instance_id()==old_world,"dragging slider does not rebuild every tick, kind=%d"%kind_index)
		await mouse_button(false,end); await settled(scene)
		expect(scene.world.get_instance_id()!=old_world and is_equal_approx(scene.current_plan.settings[key],slider.value),"slider release applies latest value without generate, kind=%d value=%f generated=%f changed=%s dragging=%s"%[kind_index,slider.value,scene.current_plan.settings[key],scene.world.get_instance_id()!=old_world,scene.parameter_dragging])
		expect(scene.camera.transform.is_equal_approx(camera_before),"automatic parameter update preserves camera")
	# Real keyboard input also applies without a drag-ended signal.
	var height_slider: HSlider=scene.controls.height
	height_slider.grab_focus()
	var key_event := InputEventKey.new()
	key_event.keycode=KEY_LEFT; key_event.pressed=true
	root.push_input(key_event,true); await process_frame
	key_event.pressed=false; root.push_input(key_event,true)
	await settled(scene)
	expect(is_equal_approx(scene.current_plan.settings.height,height_slider.value),"keyboard parameter edits apply automatically")
	scene._select_kind(0); await settled(scene)
	await click(scene.draw_button); await settled(scene)
	await draw(scene,[[-4,2],[4,2]]); await settled(scene)
	var fence_paths: Array=scene.drawn_paths.duplicate(true)
	scene._select_kind(1); await settled(scene)
	expect(scene.draw_button.visible and scene.drawn_paths.is_empty(),"rack has its own drawing state")
	await click(scene.draw_button); await settled(scene)
	await mouse_motion(screen_point(scene,gentle[0]))
	expect(scene.brush.cursor.visible,"rack draw cursor uses the ground ring")
	await draw(scene,gentle,false); await create_timer(.2).timeout
	expect(not scene.brush.last_plan.has("error") and is_instance_valid(scene.brush.preview),"gentle path shows live rack preview")
	await capture("01-preview")
	await mouse_button(false,screen_point(scene,gentle[-1])); await settled(scene)
	expect(scene.custom_path and scene.current_plan.kind=="rack" and not scene.drawn_paths.is_empty(),"release creates drawn bamboo rack")
	var rack_paths: Array=scene.drawn_paths.duplicate(true)
	var post_count: int=0
	var bamboo: MultiMesh=scene.world.get_child(0).get_child(0).get_node("bamboo_near").multimesh
	for i: int in bamboo.instance_count:
		var pose: Transform3D=bamboo.get_instance_transform(i)
		if pose.basis.x.length()>1.25:
			post_count+=1
			var foot: Vector3=pose*Vector3(0,0,-.5)
			expect(absf(foot.y-Kit.ground(foot.x,scene.current_plan.settings.slope)+.045)<.001,"drawn rack posts follow ground at their actual feet")
	expect(post_count==scene.current_plan.points.size()*2,"each turning frame shares exactly two posts")
	await capture("02-drawn")
	scene.target=Vector3(-1,2.2,-1.6); scene.pitch=.6; scene.yaw=.4
	scene.distance=3; scene.desired_distance=3; scene._update_camera()
	await capture("02a-turn-joint")
	scene.yaw+=PI; scene._update_camera(); await capture("02b-turn-back")
	scene.focus("all")
	await draw(scene,[[1,3],[3,3],[3,5]],false); await create_timer(.2).timeout
	expect(not scene.brush.last_plan.has("error"),"sharp stroke previews its feasible route without an angle warning")
	var preview_paths: Array=scene.brush.edit_result.get("paths",[]).duplicate(true)
	await capture("03a-sharp-preview")
	await mouse_button(false,screen_point(scene,[3,5])); await settled(scene)
	expect(scene.drawn_paths.size()==2 and scene.drawn_paths==preview_paths,"release commits exactly the fitted route shown in preview")
	await capture("03b-sharp-fitted")
	await click(scene.undo_button); await settled(scene)
	expect(scene.drawn_paths==rack_paths,"undo restores the rack before the fitted addition")
	scene.controls.height.value=2.5; scene.controls.slope.value=.12
	# A second request arriving during the generation frame must not be lost.
	scene.regenerate(false)
	scene.controls.height.value=2.6; scene.regenerate(false)
	await settled(scene)
	expect(scene.drawn_paths==rack_paths and is_equal_approx(scene.current_plan.settings.height,2.6) and is_equal_approx(scene.current_plan.settings.slope,.12),"automatic parameter edits preserve the path and use latest values, including busy requests")
	await capture("04-sloped")
	await click(scene.erase_button); await settled(scene)
	await mouse_motion(screen_point(scene,[-2.5,-2]))
	expect(scene.brush.cursor.visible,"rack eraser shows its ring")
	await draw(scene,[[-2.5,-2]]); await settled(scene)
	expect(scene.drawn_paths.size()==2,"rack can be split with the eraser")
	await capture("05-erased")
	var cut: Array=scene.drawn_paths.duplicate(true)
	await click(scene.draw_button); await settled(scene)
	await draw(scene,[cut[0].points[-1],cut[1].points[0]]); await settled(scene)
	expect(scene.drawn_paths.size()==1,"drawing between rack ends reconnects the structure")
	await capture("06-rejoined")
	await click(scene.undo_button); await settled(scene)
	expect(scene.drawn_paths==cut,"rack undo restores both cut pieces")
	scene._select_kind(0); await settled(scene)
	expect(scene.drawn_paths==fence_paths,"rack editing never replaces railing drawing")
	scene._select_kind(1); await settled(scene)
	expect(scene.drawn_paths==cut,"switching back restores rack editing and its history")
	expect(is_equal_approx(scene.current_plan.settings.height,2.6) and is_equal_approx(scene.current_plan.settings.slope,.12),"restoring a drawn rack also preserves the parameters that made its path valid")
	await click(scene.export_button)
	var exported: Dictionary=JSON.parse_string(DisplayServer.clipboard_get())
	expect(exported.kind=="rack" and exported.parameters.paths.size()==cut.size(),"copied rack parameters include all edited pieces")
	for i: int in cut.size():
		expect(exported.parameters.paths[i].closed==cut[i].closed and exported.parameters.paths[i].points.size()==cut[i].points.size(),"export preserves each path's structure")
		for j: int in cut[i].points.size():
			var original: Array=cut[i].points[j]
			var copied: Array=exported.parameters.paths[i].points[j]
			expect(Vector2(original[0],original[1]).distance_to(Vector2(copied[0],copied[1]))<.00001,"export preserves coordinates across JSON numeric round trip")
	await click(scene.preset_button); await settled(scene)
	expect(not scene.custom_path and not scene.brush.enabled,"rack preset can be restored")
	scene.queue_free(); await process_frame
	print("COMPONENT_RACK_DRAWING_TEST failures=%s"%JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)

func check_fitting() -> void:
	var shapes: Array = [
		[[-3,0],[0,0],[0,3]],
		[[-4,0],[2,0],[-2,1]],
		[[-4,-2],[0,-2],[0,2],[4,2]],
		[[-3,-3],[3,-3],[3,3],[-3,3],[-3,-3]],
		[[0,0],[3,3],[0,3],[3,0]],
		[[0,0],[3,0],[.1,.1]]]
	for kind: String in ["railing","rack"]:
		for width: float in ([1.0,3.0] if kind=="rack" else [1.0]):
			for stroke: Array in shapes:
				var start: int=Time.get_ticks_usec()
				var plan: Dictionary=Kit.plan("自动拟合",{"stroke":stroke,"width":width},kind)
				print("FIT_CASE kind=%s width=%s stroke=%s ms=%f points=%s"%[kind,width,stroke,(Time.get_ticks_usec()-start)/1000.0,plan.get("points",[])])
				expect(not plan.has("error"),"automatic fitting accepts sharp, folded and closed strokes: %s"%plan.get("error",""))
				if plan.has("error"): continue
				var paths: Array=Kit.Edit.from_plan(plan)
				var replay: Dictionary=Kit.plan("自动拟合",{"paths":paths,"width":width},kind)
				expect(not replay.has("error") and Kit.Edit.from_plan(replay)==paths,"accepted geometry is stable on regeneration")
				if kind=="rack":
					var runs: Array=plan.runs.duplicate(true)
					expect(Kit.RackPath.prepare(runs,width).is_empty(),"fitted strip has safe angles, inside spacing and no overlapping bays")
				if stroke==shapes[3]: expect(plan.closed,"a roomy drawn enclosure remains closed, including the widest rack")
				if stroke==shapes[0]:
					expect(Vector2(plan.points[0].x,plan.points[0].z).distance_to(Vector2(-3,0))<.001 and Vector2(plan.points[-1].x,plan.points[-1].z).distance_to(Vector2(0,3))<.001,"ordinary corner fitting anchors both ends")
					var gap: float=INF
					for i: int in range(plan.points.size()-1): gap=minf(gap,Path._distance(Vector2.ZERO,Vector2(plan.points[i].x,plan.points[i].z),Vector2(plan.points[i+1].x,plan.points[i+1].z)))
					expect(gap<1.4,"ordinary corner stays near the drawn bend, not a straight shortcut")
	var initial: Array=[{"points":[[-4,0],[0,0]],"closed":false}]
	var joined: Dictionary=Kit.Edit.draw(initial,[[0,0],[0,4]],1.35,"rack",1.8)
	expect(not joined.has("error") and joined.paths.size()==1,"sharp continuation fits the joined seam into one rack")
	var narrow: Dictionary=Kit.plan("加宽",{"stroke":shapes[0],"width":1.0},"rack")
	var wide: Dictionary=Kit.plan("加宽",{"paths":Kit.Edit.from_plan(narrow),"width":3.0},"rack")
	expect(not wide.has("error"),"increasing width refits the existing turn automatically")

func settled(scene: Node3D) -> void:
	await process_frame
	var deadline: int=Time.get_ticks_msec()+15000
	while scene.busy or scene.auto_update.time_left>0 or scene.regeneration_pending:
		if Time.get_ticks_msec()>deadline:
			expect(false,"component generation finishes within the test timeout")
			return
		await process_frame
	await process_frame

func check_responsiveness() -> void:
	root.size=Vector2i(3840,2160)
	output=ProjectSettings.globalize_path("res://../.local/verification/rack-responsiveness")
	DirAccess.make_dir_recursive_absolute(output)
	var scene: Node3D=load("res://scenes/procedural_lab/component_lab.tscn").instantiate()
	root.add_child(scene)
	while scene.current_plan.is_empty() or scene.busy: await process_frame
	scene._select_kind(1); await settled(scene)
	await click(scene.draw_button)
	await draw(scene,[[-5,0],[-2,0],[1,0]],false)
	scene.brush._refresh()
	var before: Array=scene.brush.edit_result.paths.duplicate(true)
	await mouse_motion(screen_point(scene,[-2,.3])); scene.brush._refresh()
	var after: Array=scene.brush.edit_result.paths
	expect(after[0].points.slice(0,before[0].points.size()-2)==before[0].points.slice(0,before[0].points.size()-2),"a sudden hairpin keeps the already successful prefix instead of starting over")
	expect(is_instance_valid(scene.brush.preview) and not scene.brush.last_plan.has("error"),"last feasible preview remains visible while the new tail cannot fit")
	await mouse_motion(screen_point(scene,[3,2])); scene.brush._refresh()
	expect(Kit.Edit.v(scene.brush.edit_result.paths[0].points[-1]).distance_to(Vector2(3,2))<.02,"drawing can continue to a new feasible endpoint after an abrupt turn")
	await mouse_button(false,screen_point(scene,[3,2]))
	expect(scene.busy and scene.generation_panel.visible,"release immediately displays generation feedback")
	await capture("01-progress")
	await settled(scene)
	var long_plan: Dictionary=Kit.plan("响应测试",{"stroke":[[-6,-5],[-2,-5],[2,0],[4,5],[6,5]],"height":2.1},"rack")
	scene.accept_paths(Kit.Edit.from_plan(long_plan))
	await process_frame
	expect(scene.busy and scene.generation_panel.visible,"long rack also displays generation progress")
	var max_gap: int=0
	var frames: int=0
	var last: int=Time.get_ticks_usec()
	while scene.busy:
		await process_frame
		var now: int=Time.get_ticks_usec()
		max_gap=maxi(max_gap,now-last); last=now; frames+=1
	var profile: Dictionary=scene.world.get_child(0).get_child(0).get_meta("build_profile")
	var rope: MeshInstance3D=scene.world.get_child(0).get_child(0).get_node("RoofCrossLashings")
	expect(rope.mesh.get_surface_count()==1 and rope.mesh.surface_get_array_index_len(0)>100000,"the completed long rack includes the actual rope mesh")
	print("RACK_RESPONSIVENESS frames=%d max_frame_gap_ms=%.1f total_ms=%.1f profile=%s"%[frames,max_gap/1000.0,scene.generation_ms,profile])
	expect(frames>5 and max_gap<250000,"long rack generation keeps processing frames instead of blocking for seconds")
	expect(not scene.generation_panel.visible,"generation progress disappears only when the mesh is complete")
	await capture("02-complete")
	var world_id: int=scene.world.get_instance_id()
	var start: int=Time.get_ticks_usec()
	await click(scene.draw_button)
	print("RACK_END_DRAW_MS ",(Time.get_ticks_usec()-start)/1000.0)
	expect(not scene.busy and scene.world.get_instance_id()==world_id,"finish drawing never regenerates an unchanged rack")
	await click(scene.erase_button)
	expect(not scene.busy and scene.world.get_instance_id()==world_id,"switching to eraser also reuses the existing mesh")
	scene.queue_free(); await process_frame
	print("RACK_RESPONSIVENESS_TEST failures=%s"%JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)
