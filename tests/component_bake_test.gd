extends SceneTree
## Run twice against the same isolated --cache-dir=...; --warm verifies disk reuse.
const Bake=preload("res://layout/component_bake.gd")
const Kit=preload("res://scenes/procedural_lab/railing_kit.gd")
const Fence=preload("res://layout/fence_geometry.gd")
const Structures=preload("res://layout/garden_structures.gd")
const Plan=preload("res://layout/courtyard_plan.gd")
var failures: Array[String]=[]
var _last_frame: int=0
var _max_gap: int=0
var _cancelled_done: bool=false
class Observer extends Node:
	func progress(_done: int,_total: int) -> void: pass

func _initialize() -> void: run.call_deferred()
func expect(value: bool,message: String) -> void:
	if not value: failures.append(message);push_error(message)

func fingerprint(model: Node3D) -> String:
	var data: Array=[]
	for child: Node in model.find_children("*","GeometryInstance3D",true,false):
		var mesh: Mesh
		if child is MultiMeshInstance3D:
			mesh=child.multimesh.mesh
			data.append(child.multimesh.buffer)
		else: mesh=child.mesh
		data.append([child.transform,child.custom_aabb,child.visibility_range_begin,child.visibility_range_end,child.cast_shadow])
		for i: int in mesh.get_surface_count():
			data.append(mesh.surface_get_arrays(i))
			data.append(RenderingServer.mesh_get_surface(mesh.get_rid(),i).get("lods",[]))
			var material: StandardMaterial3D=mesh.surface_get_material(i)
			expect(material!=null and not material.normal_enabled,"baked materials retain disabled bump maps")
			data.append([material.albedo_texture.resource_path,material.albedo_color,material.roughness])
	return var_to_bytes(data).hex_encode().sha256_text()

func run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--cache-dir="): Bake.directory=argument.trim_prefix("--cache-dir=")
	expect(Bake.directory!="user://component_bakes","test requires isolated cache")
	if not failures.is_empty(): quit(1);return
	var warm: bool="--warm" in OS.get_cmdline_user_args()
	var recipes: Array=[Kit.plan("成品验证",{},"rack"),Kit.plan("成品验证",{"path":2,"slope":.15},"railing")]
	var record: Dictionary={}
	var saved: Dictionary={}
	var reference: String=Bake.directory.path_join("geometry.json")
	if warm: saved=JSON.parse_string(FileAccess.get_file_as_string(reference))
	for recipe: Dictionary in recipes:
		var start: int=Time.get_ticks_usec()
		var model: Node3D=Kit.build(recipe)
		var elapsed: float=(Time.get_ticks_usec()-start)/1000.0
		expect(model.get_meta("component_cache_hit",false)==warm,"cold generates and fresh process reuses: "+recipe.kind)
		expect(FileAccess.file_exists(Bake.directory.path_join(Bake.key(recipe)+".scn")),"finished model persisted")
		var digest: String=fingerprint(model)
		record[recipe.kind]=digest
		if warm: expect(digest==saved[recipe.kind],"restart preserves transforms, LOD, geometry and materials: "+recipe.kind)
		start=Time.get_ticks_usec()
		var copy: Node3D=Kit.build(recipe)
		print("BAKE_REUSE kind=%s ms=%.2f"%[recipe.kind,(Time.get_ticks_usec()-start)/1000.0])
		expect(copy.get_meta("component_cache_hit",false),"unchanged recipe skips generation")
		expect(model.get_child(0).multimesh==copy.get_child(0).multimesh,"first reuse shares the original generated batch")
		expect(fingerprint(copy)==digest,"round trip preserves finished appearance")
		var copy2: Node3D=Kit.build(recipe)
		expect(copy.get_child(0).multimesh==copy2.get_child(0).multimesh,"live copies share cached batch resources")
		var changed: Dictionary=recipe.duplicate(true);changed.seed="另一种子"
		expect(Bake.restore(changed)==null,"changed recipe cannot reuse wrong bake")
		var file:=FileAccess.open(Bake.directory.path_join(Bake.key(recipe)+".scn"),FileAccess.READ)
		print("BAKE_METRIC kind=%s warm=%s ms=%.2f bytes=%d"%[recipe.kind,warm,elapsed,file.get_length()]);file.close()
		copy.free();copy2.free();model.free()
	if not warm:
		var file:=FileAccess.open(reference,FileAccess.WRITE);file.store_string(JSON.stringify(record));file.close()
	var spans: Array[Dictionary]=[]
	for x: int in 12: spans.append({"a":Vector3(x,.14,1),"b":Vector3(x+1,.14,1),"height":1.0})
	var fence: Node3D=Fence.build(spans,"crossed")
	var post_count: int=0
	for post: MultiMeshInstance3D in fence.find_children("fence_post_near","MultiMeshInstance3D",true,false): post_count+=post.multimesh.instance_count
	expect(post_count==13,"chunk seams share one post without duplicates")
	var changed_spans: Array[Dictionary]=spans.duplicate(true);changed_spans.pop_back()
	var edited: Node3D=Fence.build(changed_spans,"crossed")
	expect(edited.get_child(0).get_meta("component_cache_hit",false),"local fence edit reuses untouched chunk")
	expect(edited.get_meta("fence_spans")==changed_spans and edited.has_node("Contacts"),"gate and collision source remain layout-owned")
	fence.free();edited.free()
	var plan:=Plan.new()
	var rack: Node3D=Structures.trellis(plan)
	plan.anchors.trellis+=Vector3(3,0,2)
	var moved: Node3D=Structures.trellis(plan)
	expect(moved.get_node("BakedRack").get_meta("component_cache_hit",false),"moving rack reuses completed local geometry")
	expect(moved.get_node("BakedRack").get_meta("component_bake_key")==rack.get_node("BakedRack").get_meta("component_bake_key"),"placement does not invalidate rack bake")
	rack.free();moved.free()
	if not warm:
		var long_recipe: Dictionary=Kit.plan("成品分批",{"stroke":[[-6,-5],[-2,-5],[2,0],[4,5],[6,5]],"height":2.1},"rack")
		_last_frame=Time.get_ticks_usec();process_frame.connect(track_frame)
		var start: int=Time.get_ticks_usec()
		var long_model: Node3D=await Kit.build_async(long_recipe,self,func(_done: int,_total: int) -> void: pass)
		var elapsed: float=(Time.get_ticks_usec()-start)/1000.0
		await process_frame
		process_frame.disconnect(track_frame)
		print("BAKE_ASYNC total_ms=%.2f max_frame_gap_ms=%.2f"%[elapsed,_max_gap/1000.0])
		expect(_max_gap<250000,"final packing and disk save do not stall for seconds")
		expect(long_model.get_meta("component_cache_saved",false),"async completion persists full finished geometry")
		long_model.free()
		var observer:=Observer.new();root.add_child(observer)
		long_recipe.seed="取消生成"
		cancel_build(long_recipe,observer)
		observer.free()
		while not _cancelled_done: await process_frame
	var stale: Dictionary=recipes[1].duplicate(true);stale.seed="失效成品"
	var wrong_root:=Node3D.new();wrong_root.set_meta("component_bake_key","invalid")
	var wrong_scene:=PackedScene.new();wrong_scene.pack(wrong_root);wrong_root.free()
	ResourceSaver.save(wrong_scene,Bake.directory.path_join(Bake.key(stale)+".scn"))
	var recovered: Node3D=Kit.build(stale)
	expect(recovered.get_meta("component_cache_saved",false) and recovered.get_child_count()>0,"invalid saved signature is replaced with complete geometry")
	recovered.free()
	# An unwritable derived cache must not remove usable geometry or touch farm saves.
	var blocker: String=Bake.directory.path_join("write-blocker")
	var file:=FileAccess.open(blocker,FileAccess.WRITE);file.store_string("file");file.close()
	Bake.directory=blocker.path_join("child")
	var usable: Node3D=Kit.build(recipes[1])
	expect(not usable.get_meta("component_cache_saved",true) and usable.get_child_count()>0,"cache write failure retains rendered model")
	usable.free()
	print("COMPONENT_BAKE_TEST failures=",JSON.stringify(failures))
	quit(0 if failures.is_empty() else 1)

func track_frame() -> void:
	var now: int=Time.get_ticks_usec();_max_gap=maxi(_max_gap,now-_last_frame);_last_frame=now

func cancel_build(recipe: Dictionary,observer: Node) -> void:
	var model: Node3D=await Kit.build_async(recipe,self,observer.progress)
	expect(model==null and Bake.restore(recipe)==null,"closed editor discards incomplete build without caching it")
	if model!=null: model.free()
	_cancelled_done=true
