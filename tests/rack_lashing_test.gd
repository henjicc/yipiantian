extends "res://../tests/component_lab_scene_test.gd"
const Parts = preload("res://scenes/procedural_lab/kit_parts.gd")

func _run() -> void:
	if "--runtime-review" in OS.get_cmdline_user_args() or "--lod-quality-only" in OS.get_cmdline_user_args():
		await runtime_review()
		return
	check_contact()
	output=ProjectSettings.globalize_path("res://../.local/verification/rack-lashing")
	DirAccess.make_dir_recursive_absolute(output)
	var railing_rope: StandardMaterial3D
	for source: Dictionary in Parts._source("fence_post"):
		for surface: int in source.mesh.get_surface_count():
			var mat: StandardMaterial3D=source.mesh.surface_get_material(surface)
			if mat.resource_name=="MutedHemp": railing_rope=mat
	var binding: StandardMaterial3D=Parts._source("binding")[0].mesh.surface_get_material(0)
	expect(railing_rope!=null,"railing rope is available")
	if railing_rope!=null:
		expect(binding.albedo_texture==railing_rope.albedo_texture and binding.albedo_color.is_equal_approx(railing_rope.albedo_color),"frame and railing share rope texture and tint")
		expect(is_equal_approx(binding.roughness,railing_rope.roughness) and is_equal_approx(binding.metallic_specular,railing_rope.metallic_specular),"frame and railing share matte response")
	expect(not binding.normal_enabled and binding.normal_texture==null,"rope relief remains disabled")
	var binding_uv: PackedVector2Array=Parts._source("binding")[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var uv_bounds := Rect2(binding_uv[0],Vector2.ZERO)
	for uv: Vector2 in binding_uv: uv_bounds=uv_bounds.expand(uv)
	print("ROPE_UV_BOUNDS ",uv_bounds)
	var cases: Array = [{},{"height":2.1},{"height":2.1,"width":3.0,"slope":.18},{"length":2.4,"height":1.6,"width":1.0,"slope":-.18},{"length":8.0,"height":2.8,"width":3.0,"slope":.18},
		{"stroke":[[-2,-4],[2,4]],"height":2.1,"width":3.0,"slope":.18},
		{"stroke":[[-4,-2],[-1,-2],[2,-1],[4,.3]],"height":2.1,"width":1.8,"slope":.12},
		{"stroke":[[-3,0],[0,0],[0,3]],"height":2.1,"width":3.0,"slope":.18},
		{"stroke":[[1,3],[3,3],[3,5]],"height":2.1,"width":1.8,"slope":0.0}]
	if "--fitting-only" in OS.get_cmdline_user_args(): cases=cases.slice(-2)
	for options: Dictionary in cases:
		var model: Node3D=Kit.build(Kit.plan("绑绳检查",options,"rack"))
		var ropes: MeshInstance3D=model.get_node("RoofCrossLashings")
		expect(ropes.mesh.surface_get_material(0)==binding,"roof shares frame rope material instance")
		var vertices: PackedVector3Array=ropes.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var roof_uv: PackedVector2Array=ropes.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		for uv: Vector2 in roof_uv:
			if not uv_bounds.grow(.0001).has_point(uv):
				expect(false,"roof and frame sample the same rope region: "+str(uv))
				break
		var normal_data: PackedVector3Array=ropes.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
		var index_data: PackedInt32Array=ropes.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		var surface_data: Dictionary=RenderingServer.mesh_get_surface(ropes.mesh.get_rid(),0)
		var lods: Array=surface_data.get("lods",[])
		expect(lods.size()==1,"one shared-vertex distance detail tier")
		var low: PackedInt32Array=lod_indices(surface_data)
		expect(not low.is_empty() and low.size()<index_data.size(),"distance tier actually reduces triangles")
		for index: int in low:
			if index<0 or index>=vertices.size():
				expect(false,"distance tier addresses real rendered vertices")
				break
		if options.is_empty():
			var near_loops: int=closed_components(vertices,index_data)
			var far_loops: int=closed_components(vertices,low)
			expect(near_loops==85*4 and far_loops==near_loops,"near and distant tiers retain all four closed turns at all 85 joints")
			print("ROPE_CLOSED_LOOPS near=%d distant=%d"%[near_loops,far_loops])
		var bad_faces: int=0
		for index: int in range(0,index_data.size(),3):
			var a: int=index_data[index]; var b: int=index_data[index+1]; var c: int=index_data[index+2]
			if (vertices[b]-vertices[a]).cross(vertices[c]-vertices[a]).dot(normal_data[a]+normal_data[b]+normal_data[c])>0.000000001:
				bad_faces+=1
				if bad_faces<=4: print("ROPE_FACE_FOLD ",vertices[a]," ",vertices[b]," ",vertices[c])
		expect(bad_faces==0,"rope faces use Godot clockwise winding, including bent post joints: %d"%bad_faces)
		var deepest: float=0.0
		var bad: Vector3
		var pole_bad: int=-1
		for child: Node in model.get_children():
			if child.name!="bamboo_near": continue
			var batch: MultiMesh=child.multimesh
			expect(absf(batch.get_instance_transform(0).basis.determinant())>.0001,"renderer provides real bamboo instance transforms")
			for pole: int in batch.instance_count:
				var transform: Transform3D=batch.get_instance_transform(pole)
				var inverse: Transform3D=transform.affine_inverse()
				for index: int in vertices.size():
					var v: Vector3=inverse*vertices[index]
					if absf(v.z)>.5: continue
					var depth: float=(.039-Vector2(v.x,v.y).length())*transform.basis.x.length()
					if depth>deepest: deepest=depth; bad=vertices[index]; pole_bad=pole
		expect(deepest<.0025,"roof cord outside actual pole cores %s depth=%f point=%s pole=%d"%[options,deepest,bad,pole_bad])
		print("RACK_LASHING_GEOMETRY options=%s triangles=%d distant_triangles=%d penetration=%f"%[options,index_data.size()/3,low.size()/3,deepest])
		model.free()
	if "--geometry-only" in OS.get_cmdline_user_args():
		print("RACK_LASHING_GEOMETRY_TEST failures=%s"%JSON.stringify(failures))
		quit(0 if failures.is_empty() else 1)
		return
	var scene: Node3D=load("res://scenes/procedural_lab/component_lab.tscn").instantiate()
	root.add_child(scene)
	while scene.current_plan.is_empty() or scene.busy: await process_frame
	scene._select_kind(1)
	while scene.busy: await process_frame
	await capture("01-whole")
	scene.focus("joint"); await capture("02-front")
	scene.target=Vector3(-1.35,2.23,.42); scene.pitch=.55; scene.yaw=.65
	scene.distance=1.5; scene.desired_distance=1.5; scene._update_camera()
	await capture("02a-tight-contact")
	scene.yaw+=PI; scene._update_camera(); await capture("02b-tight-reverse")
	scene.focus("joint")
	scene.focus("reverse"); await capture("03-back")
	scene.pitch=1.22; scene.yaw=.05
	scene.target=Vector3(0,scene._stage_height(scene.current_plan.settings)+Kit.ground(0,0)+2.12,0)
	scene.distance=4.0; scene.desired_distance=4.0; scene._update_camera()
	await capture("04-top")
	scene.controls.slope.value=.18
	scene.controls.width.value=3.0
	await click(scene.generate_button)
	while scene.busy: await process_frame
	scene.focus("joint"); await capture("05-slope")
	scene.distance=40; scene.desired_distance=40; scene._update_camera(); await capture("06-far")
	scene.focus("joint"); await capture("07-return")
	scene.queue_free(); await process_frame
	print("RACK_LASHING_TEST failures=%s"%JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)

func check_contact() -> void:
	# Isolated real-size crossing: test seating on the upper bamboo rather
	# than only testing that a very loose cord does not penetrate the wood.
	var lashing := Kit.Lashing.new()
	var upper_pose := Transform3D(Basis(Quaternion(Vector3.BACK,Vector3.RIGHT)).scaled_local(Vector3(.58,.58,2)),Vector3(0,.05,0))
	var lower_pose := Transform3D(Basis.IDENTITY.scaled(Vector3(.68,.68,2)),Vector3.ZERO)
	lashing.cross_joint([
		{"pose":lower_pose,"center":lower_pose.origin,"axis":Vector3.BACK,"radius":.046*.68},
		{"pose":upper_pose,"center":upper_pose.origin,"axis":Vector3.RIGHT,"radius":.046*.58}],Vector3(0,.025,0),Vector3.RIGHT)
	var gaps: Array[float]=[]
	for start: int in range(0,lashing.vertices.size(),7):
		var center := Vector3.ZERO
		for j: int in 6: center+=lashing.vertices[start+j]/6
		if center.y<.05+.039*.58*.8 or absf(center.z)>.039*.58*.5: continue
		var radius: float=0
		for j: int in 6: radius=maxf(radius,center.distance_to(lashing.vertices[start+j]))
		gaps.append(Vector2(center.y-.05,center.z).length()-.039*.58-radius)
	gaps.sort()
	expect(gaps.size()>=8,"enough upper contact arc samples")
	if gaps.size()<8: return
	var median: float=gaps[gaps.size()/2]
	print("ROPE_CONTACT median_gap=",median," max_crossing_gap=",gaps[-1])
	expect(median<.002,"rope seats within 2mm on bamboo contact arcs: %f"%median)
	expect(gaps[-1]<.008,"only a cord thickness is allowed at over-under crossings: %f"%gaps[-1])

func lod_indices(surface: Dictionary) -> PackedInt32Array:
	var result := PackedInt32Array()
	var levels: Array=surface.get("lods",[])
	if levels.is_empty(): return result
	var bytes: PackedByteArray=levels[-1].index_data
	var stride: int=2 if surface.vertex_count<=65536 else 4
	for index: int in range(0,bytes.size(),stride):
		result.append(bytes.decode_u16(index) if stride==2 else bytes.decode_u32(index))
	return result

func closed_components(vertices: PackedVector3Array, indices: PackedInt32Array) -> int:
	# Weld only geometric seams for this audit; runtime UV seams stay intact.
	var welded: Dictionary={}
	var remap := PackedInt32Array()
	for vertex: Vector3 in vertices:
		var key: Vector3=vertex.snapped(Vector3.ONE*.000001)
		if not welded.has(key): welded[key]=welded.size()
		remap.append(welded[key])
	var edges: Dictionary={}
	var neighbors: Dictionary={}
	for i: int in range(0,indices.size(),3):
		for j: int in 3:
			var a: int=remap[indices[i+j]]
			var b: int=remap[indices[i+(j+1)%3]]
			var edge := Vector2i(mini(a,b),maxi(a,b))
			edges[edge]=edges.get(edge,0)+1
			if not neighbors.has(a): neighbors[a]=[]
			neighbors[a].append(b)
	var open_edges: int=0
	for count: int in edges.values():
		if count!=2: open_edges+=1
	expect(open_edges==0,"closed rope tubes have no missing/nonmanifold edges: %d"%open_edges)
	var seen: Dictionary={}
	var components: int=0
	for vertex: int in neighbors:
		if seen.has(vertex): continue
		components+=1
		var pending: Array[int]=[vertex]
		seen[vertex]=true
		while not pending.is_empty():
			for neighbor: int in neighbors[pending.pop_back()]:
				if not seen.has(neighbor):
					seen[neighbor]=true; pending.append(neighbor)
	return components

func runtime_review() -> void:
	var label: String="before" if "--before" in OS.get_cmdline_user_args() else "after"
	output=ProjectSettings.globalize_path("res://../.local/verification/rack-runtime/"+label)
	DirAccess.make_dir_recursive_absolute(output)
	var scene: Node3D=load("res://scenes/procedural_lab/component_lab.tscn").instantiate()
	root.add_child(scene)
	while scene.current_plan.is_empty() or scene.busy: await process_frame
	scene._select_kind(1)
	while scene.busy: await process_frame
	if "--lod-quality-only" in OS.get_cmdline_user_args():
		var ropes: MeshInstance3D=scene.world.find_child("RoofCrossLashings",true,false)
		var original: Mesh=ropes.mesh
		var counts: Array[int]=[]
		scene.target=Vector3(-1.35,2.23,.42); scene.pitch=.55; scene.yaw=.65
		scene.distance=14; scene.desired_distance=14; scene._update_camera()
		for scale: float in [1.0,.33,1.0]:
			root.scaling_3d_scale=scale
			var visible: int=await visible_primitives()
			ropes.hide()
			counts.append(visible-await visible_primitives())
			ropes.show()
			await capture("quality-"+str(scale))
		print("ROPE_QUALITY full_low_return_triangles=",counts)
		expect(counts[0]>=counts[1] and counts[1]>0 and counts[0]==counts[2],"render resolution changes preserve ropes and return to the same detail")
		expect(ropes.mesh==original and not scene.busy,"quality changes reuse the generated mesh")
		scene.queue_free(); await process_frame
		print("RACK_LOD_QUALITY_TEST failures=",JSON.stringify(failures))
		quit(0 if failures.is_empty() else 1)
		return
	for kind: String in ["default","long"]:
		if kind=="long":
			scene.controls.length.value=8
			scene.controls.width.value=3
			await click(scene.generate_button)
			while scene.busy: await process_frame
		scene.focus("all")
		await measure(scene,kind)
		var ropes: MeshInstance3D=scene.world.find_child("RoofCrossLashings",true,false)
		expect(ropes!=null,"complete roof ropes exist for "+kind)
		var arrays: Array=ropes.mesh.surface_get_arrays(0)
		measurements[-1]["rope_triangles"]=arrays[Mesh.ARRAY_INDEX].size()/3
		measurements[-1]["rope_vertices"]=arrays[Mesh.ARRAY_VERTEX].size()
		measurements[-1]["rope_array_bytes"]=arrays[Mesh.ARRAY_VERTEX].size()*32+arrays[Mesh.ARRAY_INDEX].size()*4
		var surface_data: Dictionary=RenderingServer.mesh_get_surface(ropes.mesh.get_rid(),0)
		var low: PackedInt32Array=lod_indices(surface_data)
		measurements[-1]["rope_lod_triangles"]=low.size()/3
		measurements[-1]["rope_array_bytes"]+=low.size()*4
		measurements[-1]["rope_gpu_buffer_bytes"]=surface_data.vertex_data.size()+surface_data.attribute_data.size()+surface_data.index_data.size()
		for level: Dictionary in surface_data.get("lods",[]):
			measurements[-1]["rope_gpu_buffer_bytes"]+=level.index_data.size()
		measurements[-1]["rendered_primitives"]=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		await capture(kind+"-whole")
		ropes.hide()
		await measure(scene,kind+"-hidden-roof-ropes")
		ropes.show()
		if kind=="default":
			scene.target=Vector3(-1.35,2.23,.42); scene.pitch=.55; scene.yaw=.65
			scene.distance=1.5; scene.desired_distance=1.5; scene._update_camera()
			await capture("close-front")
			scene.yaw+=PI; scene._update_camera(); await capture("close-back")
			scene.focus("joint"); await capture("joint")
			scene.pitch=1.22; scene.yaw=.05
			scene.distance=4; scene.desired_distance=4; scene._update_camera(); await capture("top")
		scene.distance=40; scene.desired_distance=40; scene._update_camera()
		await capture(kind+"-far")
		scene.focus("joint"); await capture(kind+"-return")
		if kind=="default" and label=="after": await check_distance_tiers(scene,ropes)
	var file := FileAccess.open(output+"/measurements.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(measurements,"\t")); file.close()
	print("RACK_RUNTIME ",JSON.stringify(measurements))
	scene.queue_free(); await process_frame
	print("RACK_RUNTIME_TEST failures=",JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)

func check_distance_tiers(scene: Node3D, ropes: MeshInstance3D) -> void:
	scene.target=Vector3(-1.35,2.23,.42); scene.pitch=.55; scene.yaw=.65
	var original_mesh: Mesh=ropes.mesh
	var original_world: Node3D=scene.world
	for distance: float in [1.5,8.0,14.0,25.0,40.0,1.5]:
		scene.distance=distance; scene.desired_distance=distance; scene._update_camera()
		var visible: int=await visible_primitives()
		ropes.hide()
		var hidden: int=await visible_primitives()
		ropes.show()
		var triangles: int=visible-hidden
		print("ROPE_DISTANCE distance=",distance," visible_triangles=",triangles)
		if distance==1.5:
			expect(triangles==original_mesh.surface_get_array_index_len(0)/3,"close view restores the full rope detail")
		elif distance==14 or distance==25:
			expect(triangles>0 and triangles<original_mesh.surface_get_array_index_len(0)/3,"distant view draws complete simplified ropes")
		elif distance==40: expect(triangles==0,"existing far cutoff culls the roof ropes")
		if distance in [8.0,14.0,25.0]: await capture("lod-"+str(distance))
		expect(ropes.mesh==original_mesh and scene.world==original_world and not scene.busy,"camera distance changes reuse the mesh without rebuilding")

func visible_primitives() -> int:
	for i: int in 4: await process_frame
	return RenderingServer.viewport_get_render_info(root.get_viewport_rid(),RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
