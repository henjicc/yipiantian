extends RefCounted
## Authored wooden kit, cached in spatial chunks. Openings remain layout-owned.
const ConstructionMesh=preload("res://layout/construction_mesh.gd")
const Parts=preload("res://scenes/procedural_lab/kit_parts.gd")
const Bake=preload("res://layout/component_bake.gd")
const CHUNK_SIZE := 6.0
static var _pole_arrays: Array=[]
static func build(spans: Array[Dictionary], style: String = "bamboo") -> Node3D:
	assert(style in preload("res://layout/courtyard_plan.gd").FENCE_STYLES)
	var holder := Node3D.new()
	holder.name = "BoundaryFence"
	holder.set_meta("fence_spans",spans)
	holder.set_meta("fence_style",style)
	var posts: Dictionary = {}
	var chunks: Dictionary = {}
	for span: Dictionary in spans:
		for p: Vector3 in [span.a,span.b]:
			var key := Vector2i(roundi(p.x*10000),roundi(p.z*10000))
			if not posts.has(key) or span.height>posts[key].height:
				posts[key]={"at":p,"height":span.height,"axis":(span.b-span.a).normalized()}
		_chunk(chunks,(span.a+span.b)*.5).spans.append(span)
	for post: Dictionary in posts.values():
		_chunk(chunks,post.at).posts.append(post)
	for chunk: Dictionary in chunks.values():
		chunk.kind="wood_fence";chunk.style=style
		var model: Node3D=Bake.restore(chunk)
		if model==null:
			model=_wood_chunk(chunk);Bake.store(model,chunk)
		holder.add_child(model)
	var contacts:=preload("res://presentation/fence_contacts.gd").new()
	contacts.name="Contacts";holder.add_child(contacts)
	return holder

static func _chunk(chunks: Dictionary, at: Vector3) -> Dictionary:
	var cell:=Vector2i(floori(at.x/CHUNK_SIZE),floori(at.z/CHUNK_SIZE))
	if not chunks.has(cell): chunks[cell]={"spans":[],"posts":[]}
	return chunks[cell]

static func _wood_chunk(chunk: Dictionary) -> Node3D:
	var parts:=Parts.new()
	for post: Dictionary in chunk.posts:
		var along:=Vector3(post.axis.x,0,post.axis.z).normalized()
		var pose:=Transform3D(Basis(Quaternion(Vector3.BACK,along)).scaled_local(Vector3(1,.85*post.height/.9,1)),post.at)
		parts.add("fence_post",pose,"near");parts.add("fence_post_low",pose,"far")
	for span: Dictionary in chunk.spans:
		for ratio: float in [.27,.67]:
			_wood_member(parts,span.a+Vector3.UP*ratio*span.height,span.b+Vector3.UP*ratio*span.height)
		if chunk.style=="crossed":
			for ends: Vector2 in [Vector2(.27,.67),Vector2(.67,.27)]:
				_wood_member(parts,span.a+Vector3.UP*ends.x*span.height,span.b+Vector3.UP*ends.y*span.height,.64)
		elif chunk.style=="picket":
			var count: int=maxi(2,ceili(span.a.distance_to(span.b)/.18))
			for i: int in range(1,count):
				var at: Vector3=span.a.lerp(span.b,float(i)/count)
				parts.span("fence_rail",at+Vector3.UP*.15*span.height,at+Vector3.UP*.77*span.height,.52)
	return parts.build()

static func _wood_member(parts: RefCounted,a: Vector3,b: Vector3,thickness: float=1.0) -> void:
	var direction: Vector3=(b-a).normalized()
	parts.span("fence_rail",a+direction*.035,b-direction*.035,thickness)

static func _pole(surface: ConstructionMesh,a: Vector3,b: Vector3,radius: float) -> void:
	var direction: Vector3 = b-a
	if _pole_arrays.is_empty():
		var shape:=CylinderMesh.new();shape.top_radius=1.0;shape.bottom_radius=1.0
		shape.height=1.0;shape.radial_segments=10;shape.rings=1
		_pole_arrays=shape.get_mesh_arrays()
	var basis := Basis(Quaternion(Vector3.UP,direction.normalized()))*Basis.from_scale(Vector3(radius,direction.length(),radius))
	surface.append(_pole_arrays,Transform3D(basis,(a+b)*.5))
