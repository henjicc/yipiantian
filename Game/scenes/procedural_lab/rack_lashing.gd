extends RefCounted
## Roof lashings: two diagonal pairs of closed cords around the actual poles.
const CORD := .004
const SIDES := 6
# Maximum displacement of any of the six surface vertices, not just the
# centerline. Keep the contact bends, changing thickness and transported frame.
const SURFACE_ERROR := .00035
# Keep all four closed turns at distance; only reduce their rings and use
# alternate vertices of the same hexagonal cross section (2 mm radial error).
const DISTANT_SURFACE_ERROR := .001
const LOD_ERROR := .0035
const Parts = preload("res://scenes/procedural_lab/kit_parts.gd")
static var bamboo_edges := PackedVector3Array()
var vertices := PackedVector3Array()
var uvs := PackedVector2Array()
var indices := PackedInt32Array()
var normals := PackedVector3Array()
var normal_index_cursor: int=0
var normal_vertex_cursor: int=0
var render_vertices := PackedVector3Array()
var render_uvs := PackedVector2Array()
var render_indices := PackedInt32Array()
var distant_indices := PackedInt32Array()
var render_distant_indices := PackedInt32Array()
var distant_index_cursor: int=0
var joints: Array[Dictionary] = []

func _init() -> void:
	if not bamboo_edges.is_empty(): return
	# The imported source is immutable during a lab session. Slice each unique
	# mesh edge once, rather than repeating it for both adjacent triangles and
	# their UV seams at every cord turn. The cached source has a fixed size.
	var faces: PackedVector3Array=Parts._source("bamboo")[0].mesh.get_faces()
	var seen: Dictionary={}
	for i: int in range(0,faces.size(),3):
		for edge: int in 3:
			var a: Vector3=faces[i+edge]
			var b: Vector3=faces[i+(edge+1)%3]
			if seen.has([a,b]) or seen.has([b,a]): continue
			seen[[a,b]]=true
			bamboo_edges.append(a); bamboo_edges.append(b)

func queue_joint(poles: Array[Dictionary],at: Vector3,along: Vector3,posts: Array[Dictionary]) -> void:
	joints.append({"poles":poles,"at":at,"along":along,"posts":posts})

func process_joint(index: int) -> void:
	var joint: Dictionary=joints[index]
	cross_joint(joint.poles,joint.at,joint.along,joint.posts)

func cross_joint(poles: Array[Dictionary], at: Vector3, along: Vector3, posts: Array[Dictionary]=[]) -> void:
	var cross_axis: Vector3=poles[0].axis
	var up: Vector3=cross_axis.cross(along).normalized()
	var lower_paths: Array[PackedVector3Array]=[]
	for diagonal: int in 2:
		var direction: Vector3=(along+cross_axis*(1 if diagonal==0 else -1)).normalized()
		var across: Vector3=up.cross(direction).normalized()
		for turn: int in 2:
			var origin: Vector3=at+across*((turn-.5)*CORD*2.1)
			var cloud := PackedVector2Array()
			for pole: Dictionary in poles:
				_section(pole.pose,origin,across,direction,up,cloud)
			var hull: PackedVector2Array=Geometry2D.convex_hull(cloud)
			var path := PackedVector3Array()
			# The section uses the imported tapered, faceted surface. Offset only
			# by the cord radius, with a slight seating into the bamboo skin.
			for i: int in range(hull.size()-1):
				path.append(origin+direction*hull[i].x+up*hull[i].y)
			path=_simplify(path)
			if not posts.is_empty(): path=_around_posts(path,posts,poles,across)
			if diagonal==0:
				lower_paths.append(path)
			else:
				path=_over_crossings(path,lower_paths,at,across)
				if not posts.is_empty(): path=_around_posts(path,posts,poles,across)
			_tube(path,across,poles,posts)

func _section(pose: Transform3D, origin: Vector3, normal: Vector3, right: Vector3, up: Vector3, cloud: PackedVector2Array) -> void:
	var inverse: Transform3D=pose.affine_inverse()
	var local_origin: Vector3=inverse*origin
	var local_normal: Vector3=pose.basis.transposed()*normal
	var axis: Vector3=pose.basis.z.normalized()
	var projected := Vector2(axis.dot(right),axis.dot(up)).normalized()
	var transverse := Vector2(-projected.y,projected.x)
	var offsets := PackedVector2Array()
	for sample: int in 8:
		var angle: float=TAU*sample/8
		# The cord radius is measured normal to the bamboo surface, not
		# within this oblique cutting plane (whose ellipse is longer).
		offsets.append(CORD*(projected*cos(angle)/absf(axis.dot(normal))+transverse*sin(angle)))
	for i: int in range(0,bamboo_edges.size(),2):
		var a: Vector3=bamboo_edges[i]
		var b: Vector3=bamboo_edges[i+1]
		var da: float=local_normal.dot(a-local_origin)
		var db: float=local_normal.dot(b-local_origin)
		if da*db>0 or absf(da-db)<.0000001: continue
		var point: Vector3=pose*a.lerp(b,da/(da-db))-origin
		var center := Vector2(point.dot(right),point.dot(up))
		for offset: Vector2 in offsets: cloud.append(center+offset)

func _over_crossings(path: PackedVector3Array, lower_paths: Array[PackedVector3Array], at: Vector3, across: Vector3) -> PackedVector3Array:
	var result := PackedVector3Array()
	for i: int in path.size():
		var end: Vector3=path[(i+1)%path.size()]
		var steps: int=maxi(1,ceili(path[i].distance_to(end)/.004))
		for step: int in steps:
			var point: Vector3=path[i].lerp(end,float(step)/steps)
			# Only lift where this cord actually crosses the first pair.
			for lower: PackedVector3Array in lower_paths:
				for j: int in lower.size():
					var a: Vector3=lower[j]
					var delta: Vector3=lower[(j+1)%lower.size()]-a
					if delta.length_squared()<.00000001: continue
					var nearest: Vector3=a+delta*clampf((point-a).dot(delta)/delta.length_squared(),0,1)
					var distance: float=point.distance_to(nearest)
					if distance>=CORD*1.85: continue
					var outward: Vector3=(point-at)-across*(point-at).dot(across)
					point+=outward.normalized()*(CORD*1.85-distance)
			result.append(point)
	return _simplify(result)

func _around_posts(path: PackedVector3Array, posts: Array[Dictionary], poles: Array[Dictionary], across: Vector3) -> PackedVector3Array:
	var wrapped := PackedVector3Array()
	for i: int in path.size():
		var end: Vector3=path[(i+1)%path.size()]
		var steps: int=maxi(1,ceili(path[i].distance_to(end)/.008))
		for step: int in steps:
			var point: Vector3=path[i].lerp(end,float(step)/steps)
			for iteration: int in 32:
				var before: Vector3=point
				for post: Dictionary in posts:
					var axis: Vector3=(post.b-post.a).normalized()
					var height: float=(point-post.a).dot(axis)
					var radial: Vector3=point-post.a-axis*height
					var radius: float=post.radius+CORD
					var length: float=post.a.distance_to(post.b)
					if height>length+CORD or height < -CORD or radial.length()>=radius: continue
					var direction: Vector3=across-axis*across.dot(axis)
					var b: float=radial.dot(direction)
					var a: float=direction.length_squared()
					var side_step: float=(-b+sqrt(b*b+a*(radius*radius-radial.length_squared())))/a
					# Seat over the flat end when it is closer than the side.
					# Forcing every cap contact sideways creates a loose arch
					# and an abrupt return at the end of the clearance volume.
					if length+CORD-height < side_step:
						point+=axis*(length+CORD-height)
					else:
						point+=direction*side_step
				# Bending around the post must not push the cord into a crossbar.
				for pole: Dictionary in poles:
					var delta: Vector3=point-pole.center
					var radial: Vector3=delta-pole.axis*delta.dot(pole.axis)
					var radius: float=pole.radius+CORD
					if radial.length()<radius:
						point+=radial.normalized()*(radius-radial.length())
				if point.distance_squared_to(before)<.000000000001: break
			wrapped.append(point)
	return _simplify(wrapped)

func _simplify(wrapped: PackedVector3Array) -> PackedVector3Array:
	# Keep the curved contact path, remove collinear sampling vertices.
	for i: int in range(wrapped.size()-1,0,-1):
		var a: Vector3=wrapped[i-1]
		var b: Vector3=wrapped[(i+1)%wrapped.size()]
		var delta: Vector3=b-a
		if delta.length_squared()<.00000001: continue
		var nearest: Vector3=a+delta*clampf((wrapped[i]-a).dot(delta)/delta.length_squared(),0,1)
		if wrapped[i].distance_to(nearest)<.0004: wrapped.remove_at(i)
	# Projection can create a tiny out-and-back spike at a tangential contact.
	# Remove it before transporting frames; its angle bisector is undefined.
	for iteration: int in 3:
		for i: int in range(wrapped.size()-1,-1,-1):
			var incoming: Vector3=wrapped[i]-wrapped[posmod(i-1,wrapped.size())]
			var outgoing: Vector3=wrapped[(i+1)%wrapped.size()]-wrapped[i]
			if incoming.length()<.001 or outgoing.length()<.001 or incoming.normalized().dot(outgoing.normalized())<-.9:
				wrapped.remove_at(i)
	return wrapped

func _tube(path: PackedVector3Array, across: Vector3, poles: Array[Dictionary], posts: Array[Dictionary]) -> void:
	# Uniform arc-length sampling avoids thin spots and foldbacks caused by
	# tiny polygon bevel edges next to a long straight section.
	var lengths: Array[float]=[0.0]
	for i: int in path.size(): lengths.append(lengths[-1]+path[i].distance_to(path[(i+1)%path.size()]))
	var count: int=maxi(12,ceili(lengths[-1]/.011))
	var sampled := PackedVector3Array()
	var segment: int=0
	for i: int in count:
		var distance: float=lengths[-1]*i/count
		while segment<path.size()-1 and lengths[segment+1]<distance: segment+=1
		sampled.append(path[segment].lerp(path[(segment+1)%path.size()],(distance-lengths[segment])/(lengths[segment+1]-lengths[segment])))
	path=sampled
	if not posts.is_empty(): path=_around_posts(path,posts,poles,across)
	var distances: Array[float]=[0.0]
	for i: int in path.size(): distances.append(distances[-1]+path[i].distance_to(path[(i+1)%path.size()]))
	var tangents: Array[Vector3]=[]
	var frames: Array[Vector3]=[]
	var radii: Array[float]=[]
	for i: int in path.size():
		var incoming: Vector3=path[i]-path[posmod(i-1,path.size())]
		var outgoing: Vector3=path[(i+1)%path.size()]-path[i]
		var tangent: Vector3=(incoming.normalized()+outgoing.normalized()).normalized()
		var bend: float=sqrt(maxf(.001,(1+incoming.normalized().dot(outgoing.normalized()))*.5))
		radii.append(minf(CORD,minf(incoming.length(),outgoing.length())*(.28 if not posts.is_empty() else .35)*bend))
		tangents.append(tangent)
		if i==0:
			frames.append((across-tangent*across.dot(tangent)).normalized())
		else:
			frames.append(Quaternion(tangents[i-1],tangent)*frames[-1])
	# Parallel transport prevents a bent cord's cross section from abruptly
	# flipping when its tangent aligns with the original diagonal plane.
	var seam: Vector3=Quaternion(tangents[-1],tangents[0])*frames[-1]
	var twist: float=seam.signed_angle_to(frames[0],tangents[0])
	var rings := PackedVector3Array()
	for i: int in range(path.size()+1):
		var at: Vector3=path[i%path.size()]
		var tangent: Vector3=tangents[i%path.size()]
		var binormal: Vector3=frames[i%path.size()].rotated(tangent,twist*distances[i]/distances[-1]) if i<path.size() else frames[0]
		var radial: Vector3=tangent.cross(binormal).normalized()
		# Limit the cross section only at very tight support bends so adjacent
		# rings cannot fold back through one another.
		var radius: float=radii[i%path.size()]
		for j: int in range(SIDES+1):
			var angle: float=TAU*j/SIDES
			var normal: Vector3=binormal*cos(angle)+radial*sin(angle)
			rings.append(at+normal*radius)
	# The dense rings above are needed for safe contact/frame construction, but
	# not for rendering straight stretches. Decimate only after those constraints
	# are resolved, using arc length to preserve the rope texture coordinates.
	var retained: PackedInt32Array=_retain_rings(rings,distances)
	var first: int=vertices.size()
	for ring: int in retained:
		for j: int in range(SIDES+1):
			vertices.append(rings[ring*(SIDES+1)+j])
			uvs.append(Vector2(.0135+.0155*(1-absf(float(j)/SIDES*2-1)),.245-.08*distances[ring]/distances[-1]))
	for i: int in range(retained.size()-1):
		for j: int in SIDES:
			var a: int=first+i*(SIDES+1)+j
			var b: int=a+SIDES+1
			indices.append_array([a,b,a+1,a+1,b,b+1])
	var retained_rings := PackedVector3Array()
	var retained_distances: Array[float]=[]
	for ring: int in retained:
		retained_rings.append_array(rings.slice(ring*(SIDES+1),(ring+1)*(SIDES+1)))
		retained_distances.append(distances[ring])
	var distant: PackedInt32Array=_retain_rings(retained_rings,retained_distances,DISTANT_SURFACE_ERROR)
	for i: int in range(distant.size()-1):
		for j: int in range(0,SIDES,2):
			var a: int=first+distant[i]*(SIDES+1)+j
			var b: int=first+distant[i+1]*(SIDES+1)+j
			distant_indices.append_array([a,b,a+2,a+2,b,b+2])

func _retain_rings(rings: PackedVector3Array, distances: Array[float], error_limit: float=SURFACE_ERROR) -> PackedInt32Array:
	var last: int=distances.size()-1
	var retained := PackedInt32Array([0,last])
	var pending: Array[Vector2i]=[Vector2i(0,last)]
	while not pending.is_empty():
		var span: Vector2i=pending.pop_back()
		var split: int=-1
		var largest: float=error_limit*error_limit
		for ring: int in range(span.x+1,span.y):
			var fraction: float=(distances[ring]-distances[span.x])/(distances[span.y]-distances[span.x])
			for side: int in SIDES:
				var a: Vector3=rings[span.x*(SIDES+1)+side]
				var b: Vector3=rings[span.y*(SIDES+1)+side]
				var error: float=rings[ring*(SIDES+1)+side].distance_squared_to(a.lerp(b,fraction))
				if error>largest:
					largest=error; split=ring
		if split<0: continue
		retained.append(split)
		pending.append(Vector2i(span.x,split))
		pending.append(Vector2i(split,span.y))
	retained.sort()
	return retained

func complete_normals() -> void:
	if normal_vertex_cursor==vertices.size(): return
	var offset: int=normal_vertex_cursor
	var chunk_indices: PackedInt32Array=indices.slice(normal_index_cursor)
	for i: int in chunk_indices.size(): chunk_indices[i]-=offset
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices.slice(offset)
	arrays[Mesh.ARRAY_TEX_UV]=uvs.slice(offset)
	arrays[Mesh.ARRAY_INDEX]=chunk_indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	# Each completed joint is independent. Compute its real surface normals in
	# the current small batch, avoiding a second full-mesh conversion at the end.
	var surface := SurfaceTool.new()
	surface.create_from(mesh,0)
	surface.generate_normals()
	# Normal generation may split vertices. Preserve its returned indexing,
	# rather than assuming the normal count still matches the input vertices.
	surface.index()
	var finished: Array=surface.commit_to_arrays()
	var render_offset: int=render_vertices.size()
	var finished_indices: PackedInt32Array=finished[Mesh.ARRAY_INDEX]
	# SurfaceTool preserves triangle order but can merge/split vertex indices.
	# Remap the hand-built closed-cord LOD through the returned triangles.
	var remap := PackedInt32Array()
	remap.resize(vertices.size()-offset)
	for i: int in chunk_indices.size(): remap[chunk_indices[i]]=finished_indices[i]+render_offset
	for i: int in range(distant_index_cursor,distant_indices.size()):
		render_distant_indices.append(remap[distant_indices[i]-offset])
	distant_index_cursor=distant_indices.size()
	for i: int in finished_indices.size(): finished_indices[i]+=render_offset
	render_vertices.append_array(finished[Mesh.ARRAY_VERTEX])
	render_uvs.append_array(finished[Mesh.ARRAY_TEX_UV])
	normals.append_array(finished[Mesh.ARRAY_NORMAL])
	render_indices.append_array(finished_indices)
	normal_index_cursor=indices.size()
	normal_vertex_cursor=vertices.size()

func build(material: Material) -> MeshInstance3D:
	complete_normals()
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=render_vertices; arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=render_uvs; arrays[Mesh.ARRAY_INDEX]=render_indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{LOD_ERROR:render_distant_indices})
	mesh.surface_set_material(0,material)
	var node := MeshInstance3D.new()
	node.name="RoofCrossLashings"; node.mesh=mesh
	node.visibility_range_end=26
	return node
