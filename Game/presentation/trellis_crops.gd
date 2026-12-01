extends Node3D
## Crop display and root picking; time, occupancy and yield belong to FarmState.
const Slots=preload("res://layout/trellis_slots.gd")
const Construction=preload("res://layout/island_construction.gd")
const Vines=preload("res://presentation/trellis_vine.gd")
const INDEX: int=1000000
var body:=StaticBody3D.new()
var crops:=Node3D.new()
var _roots: Dictionary={}
var _keys: Dictionary={}
var _patches: Dictionary={}
var _visual_plan: RefCounted
var _layout_key: Array=[]
var _selected: String=""
var _focused: bool=false
var preview_plan: RefCounted
var _halo:=MeshInstance3D.new()
var _halo_key: Array=[]
var _placements: Dictionary={}
var _displaced: Dictionary={}

func _ready() -> void:
	body.name="TrellisPlanting";body.collision_layer=1;body.collision_mask=0
	body.set_meta("field_index",INDEX);body.set_meta("field_id",Slots.FIELD_ID)
	add_child(body);crops.name="Crops";body.add_child(crops)
	_halo.name="RootRange";body.add_child(_halo)
	var halo_material:=StandardMaterial3D.new()
	halo_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_material.albedo_color=Color(.85,.79,.51,.78)
	halo_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_material.no_depth_test=true
	_halo.material_override=halo_material

func show_state(plan: RefCounted, field: Dictionary) -> bool:
	_visual_plan=preview_plan if preview_plan!=null else plan
	var dimensions: Vector3=Construction.trellis_size(_visual_plan)
	var key: Array=Construction.trellis_parameters(_visual_plan)+[_visual_plan.construction.trellis_bay,_visual_plan.construction.trellis_paths]
	var changed: bool=key!=_layout_key
	body.transform=Construction.trellis_pose(_visual_plan)
	body.set_meta("field_size",Vector2(dimensions.y+.8,dimensions.x+.4))
	var bounds:=AABB(Vector3.ZERO,Vector3.ZERO)
	var first: bool=true
	for run: Dictionary in Construction.trellis_runs(_visual_plan):
		for pair: Array in run.points:
			var at:=Vector3(pair[0],0,pair[1])
			bounds=AABB(at,Vector3.ZERO) if first else bounds.expand(at)
			first=false
	bounds=bounds.grow(dimensions.y*.5+.25)
	bounds.position.y=-.1;bounds.size.y=dimensions.z+.5
	body.set_meta("field_bounds",bounds)
	var placements: Dictionary=Slots.placements(_visual_plan)
	var positions: Dictionary={}
	for id: String in placements: positions[id]=placements[id].position
	# Invalid shrinking previews still show the occupied roots; committing is blocked.
	_displaced.clear()
	var original: Dictionary=Slots.placements(plan)
	for id: String in field.cells:
		if not positions.has(id) and not field.cells[id].crop_id.is_empty() and original.has(id):
			_displaced[id]=true
			placements[id]=original[id];positions[id]=original[id].position
	_placements=placements
	if changed:
		for patch: Node3D in _patches.values(): patch.free()
		_patches.clear()
		for child: Node in body.get_children():
			if child is CollisionShape3D: child.free()
		for id: String in positions:
			var patch:=MeshInstance3D.new();var surface:=SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			for i: int in 24:
				for offset: Vector2 in [Vector2.ZERO,Vector2.from_angle(TAU*(i+1)/24.0)*.15,Vector2.from_angle(TAU*i/24.0)*.15]:
					var point: Vector3=positions[id]+Vector3(offset.x*.6,0,offset.y)
					point.y=Slots.soil_height(point,dimensions)+.002
					surface.add_vertex(point)
			surface.generate_normals();patch.mesh=surface.commit()
			var material:=StandardMaterial3D.new();material.albedo_color=Color("68523a");material.roughness=1
			patch.material_override=material;body.add_child(patch);_patches[id]=patch
			var collision:=CollisionShape3D.new();var shape:=BoxShape3D.new();shape.size=Vector3(.38,.08,.48)
			collision.shape=shape;collision.position=positions[id];body.add_child(collision)
		_layout_key=key
		_halo_key=[]
	for id: String in _roots.keys():
		if not positions.has(id) or field.cells.get(id,{}).get("crop_id","").is_empty():
			_roots[id].free();_roots.erase(id);_keys.erase(id)
	for id: String in positions:
		var cell: Dictionary=field.cells.get(id,{"stage":"empty","crop_id":""})
		if cell.crop_id.is_empty(): continue
		var visual_key: Array=[cell.crop_id,cell.stage,dimensions.y,dimensions.z]
		if _keys.get(id)!=visual_key:
			if _roots.has(id): _roots[id].free()
			var plant: Node3D=Vines.build(cell.crop_id,cell.stage,dimensions,true)
			for node: Node in plant.get_children():
				if node is StaticBody3D:
					node.set_meta("field_index",INDEX);node.set_meta("trellis_cell",id)
			plant.name=id;plant.set_meta("crop_id",cell.crop_id);plant.set_meta("stage_key",cell.stage)
			crops.add_child(plant);_roots[id]=plant;_keys[id]=visual_key;changed=true
		_roots[id].position=positions[id]
		_roots[id].rotation.y=placements[id].angle
	for id: String in _patches:
		var material: StandardMaterial3D=_patches[id].material_override
		material.albedo_color=Color("a85847") if _displaced.has(id) else (Color("493e2e") if field.cells.get(id,{}).get("watered",false) else Color("68523a"))
	select(_selected,_focused)
	return changed

func select(id: String, focused: bool) -> void:
	_selected=id;_focused=focused
	for key: String in _patches:
		var material: StandardMaterial3D=_patches[key].material_override
		material.emission_enabled=focused and key==id
		material.emission=Color("9a844d")
		material.emission_energy_multiplier=.55 if key==id else .28
	var wanted: Array=[id if focused else "",_layout_key]
	if wanted==_halo_key: return
	_halo_key=wanted.duplicate(true)
	_halo.visible=focused and _placements.has(id)
	if not _halo.visible: return
	var placement: Dictionary=_placements[id]
	var size: Vector3=Construction.trellis_size(_visual_plan)
	var a: Vector2=placement.a;var b: Vector2=placement.b
	var side: Vector2=(Vector2(placement.position.x,placement.position.z)-placement.middle).normalized()
	var lower: Array=[Vector3(a.x+side.x*(size.y*.5-.1),.06,a.y+side.y*(size.y*.5-.1)),Vector3(b.x+side.x*(size.y*.5-.1),.06,b.y+side.y*(size.y*.5-.1))]
	var upper: Array=[Vector3(a.x+side.x*.03,size.z,a.y+side.y*.03),Vector3(b.x+side.x*.03,size.z,b.y+side.y*.03)]
	var mesh:=ImmediateMesh.new();mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for edge: Array in [[lower[0],lower[1]],[lower[0],upper[0]],[lower[1],upper[1]],[upper[0],upper[1]]]:
		mesh.surface_add_vertex(edge[0]);mesh.surface_add_vertex(edge[1])
	mesh.surface_end();_halo.mesh=mesh

func cell_at(world: Vector3) -> String:
	var local: Vector3=body.to_local(world)
	var positions: Dictionary=Slots.slots(_visual_plan)
	for id: String in positions:
		var p: Vector3=positions[id]
		if Vector2(local.x-p.x,local.z-p.z).length()<=.28: return id
	return ""
