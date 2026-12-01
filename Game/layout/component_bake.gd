extends RefCounted
## Disposable derived geometry. Layout/seed parameters remain the editable source.
const REVISION := 1 # Bump for generator/asset changes in exported builds.
const LIMIT_BYTES := 128*1024*1024
const LIMIT_FILES := 96
static var directory: String="user://component_bakes"
static var enabled: bool=true
static var _signature: String=""
static var _warned: bool=false

static func key(recipe: Dictionary) -> String:
	if _signature.is_empty():
		var sources: String=str(REVISION)+str(Engine.get_version_info())+str(ProjectSettings.get_setting("application/config/version",""))
		# Development changes invalidate automatically; exports use the revision
		# and application version because source files may be remapped/compiled.
		for path: String in ["res://layout/component_bake.gd","res://layout/fence_geometry.gd","res://layout/garden_structures.gd","res://scenes/procedural_lab/railing_kit.gd","res://scenes/procedural_lab/kit_parts.gd","res://scenes/procedural_lab/rack_lashing.gd","res://scenes/procedural_lab/rack_path.gd","res://scenes/procedural_lab/railing_path.gd","res://scenes/procedural_lab/railing_edit.gd"]:
			if FileAccess.file_exists(path): sources+=FileAccess.get_sha256(path)
		for part: String in ["bamboo","bamboo_low","binding","node","fence_post","fence_post_low","fence_rail"]:
			var path: String="res://art/environment/parametric_kit/"+part+".glb"
			for suffix: String in ["",".import"]:
				if FileAccess.file_exists(path+suffix): sources+=FileAccess.get_sha256(path+suffix)
		_signature=sources.sha256_text()
	return (_signature+var_to_bytes(recipe).hex_encode()).sha256_text()

static func restore(recipe: Dictionary) -> Node3D:
	if not enabled or DisplayServer.get_name()=="headless": return null
	var id: String=key(recipe)
	var path: String=directory.path_join(id+".scn")
	if not FileAccess.file_exists(path): return null
	var packed: PackedScene=ResourceLoader.load(path,"PackedScene") as PackedScene
	if packed==null or not packed.can_instantiate():
		_warning("read",ERR_FILE_CORRUPT)
		return null
	var node: Node3D=packed.instantiate()
	if node.get_meta("component_bake_key","")!=id:
		node.free();_warning("signature",ERR_FILE_CORRUPT);return null
	# Keep only the scenes actually in use alive; ResourceLoader shares these
	# meshes across copies. There is no permanent in-memory model collection.
	node.set_meta("_baked_scene",packed)
	node.set_meta("component_cache_hit",true)
	return node

static func store(node: Node3D, recipe: Dictionary) -> void:
	# The headless renderer does not retain MultiMesh buffers on this engine.
	# A logic-only test must never publish an empty transform cache to the game.
	if not enabled or DisplayServer.get_name()=="headless": return
	var id: String=key(recipe)
	node.set_meta("component_bake_key",id)
	for child: Node in node.find_children("*","",true,false): child.owner=node
	var packed:=PackedScene.new()
	var error: Error=packed.pack(node)
	if error==OK: error=DirAccess.make_dir_recursive_absolute(directory)
	var temporary: String=directory.path_join(id+"-%d.tmp.scn"%OS.get_process_id())
	if error==OK: error=ResourceSaver.save(packed,temporary,ResourceSaver.FLAG_COMPRESS)
	if error==OK: error=DirAccess.rename_absolute(temporary,directory.path_join(id+".scn"))
	if error!=OK:
		_warning("write",error)
		if FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
		node.set_meta("component_cache_saved",false)
		return # Geometry remains usable; this cache is never the farm save.
	node.set_meta("component_cache_saved",true)
	# Register the just-saved scene too: the first reuse shares its existing
	# rope mesh instead of rereading and allocating a second copy from disk.
	packed.take_over_path(directory.path_join(id+".scn"))
	node.set_meta("_baked_scene",packed)
	_trim(id+".scn")

static func _warning(operation: String, error: Error) -> void:
	if _warned: return
	_warned=true
	push_warning("Component bake cache %s failed (%s); retaining generated geometry."%[operation,error_string(error)])

static func _trim(keep: String) -> void:
	var files: Array[Dictionary]=[]
	var total: int=0
	for name: String in DirAccess.get_files_at(directory):
		# Only our content-addressed derived files; never recurse or touch saves.
		if name.length()!=68 or not name.ends_with(".scn") or not name.get_basename().is_valid_hex_number(): continue
		var path: String=directory.path_join(name)
		var file:=FileAccess.open(path,FileAccess.READ)
		if file==null: continue
		var size: int=file.get_length();file.close()
		total+=size
		files.append({"name":name,"bytes":size,"time":FileAccess.get_modified_time(path)})
	files.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.time<b.time)
	var remaining: int=files.size()
	for item: Dictionary in files:
		if total<=LIMIT_BYTES and remaining<=LIMIT_FILES: break
		if item.name==keep: continue
		if DirAccess.remove_absolute(directory.path_join(item.name))==OK:
			total-=item.bytes;remaining-=1
