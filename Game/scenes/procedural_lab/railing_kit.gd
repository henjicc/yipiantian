extends RefCounted
const Parts = preload("res://scenes/procedural_lab/kit_parts.gd")
const Bake = preload("res://layout/component_bake.gd")
const DrawPath = preload("res://scenes/procedural_lab/railing_path.gd")
const Edit = preload("res://scenes/procedural_lab/railing_edit.gd")
const Lashing = preload("res://scenes/procedural_lab/rack_lashing.gd")
const RackPath = preload("res://scenes/procedural_lab/rack_path.gd")
const DEFAULTS := {"length":5.4,"height":1.05,"bay":1.35,"path":1,"slope":0.0,"width":1.8}

static func plan(seed_text: String, options: Dictionary, kind: String) -> Dictionary:
	var p: Dictionary = DEFAULTS.duplicate()
	for key: String in p: p[key] = options.get(key,p[key])
	p.length = clampf(p.length,1.67,8.0)
	p.height = clampf(p.height,.7,1.4) if kind == "railing" else clampf(p.height,1.6,3.0)
	p.bay = clampf(p.bay,.8,1.8)
	p.path = clampi(int(p.path),0,2)
	p.slope = clampf(p.slope,-.18,.18)
	p.width = clampf(p.width,.48,3.0)
	var points: Array[Vector3] = []
	var closed: bool = false
	var runs: Array = []
	if options.has("paths"):
		p.paths=options.paths.duplicate(true)
		for path: Dictionary in p.paths:
			var fitted: Dictionary = DrawPath.constrain(Edit.vectors(path.points),path.closed,p.bay,kind,p.width)
			if fitted.has("error"): return fitted
			if fitted.get("adjusted",false):
				path.points=[]
				for point: Vector2 in fitted.points: path.points.append([point.x,point.y])
				path.closed=fitted.closed
			var run_points: Array[Vector3] = []
			for point: Vector2 in fitted.points:
				run_points.append(Vector3(point.x,ground(point.x,p.slope),point.y))
			runs.append({"points":run_points,"closed":path.closed})
			points.append_array(run_points)
		closed=runs.size()==1 and runs[0].closed
	elif not options.get("stroke",[]).is_empty():
		p.stroke = options.stroke.duplicate(true)
		var fitted: Dictionary = DrawPath.fit(p.stroke,p.bay,kind,p.width)
		if fitted.has("error"): return fitted
		closed = fitted.closed
		for point: Vector2 in fitted.points: points.append(Vector3(point.x,0,point.y))
	elif kind == "railing":
		var corners: Array[Vector3] = []
		match int(p.path):
			0: corners = [Vector3(-p.length*.5,0,0),Vector3(p.length*.5,0,0)]
			1: corners = [Vector3(-p.length*.32,0,p.length*.18),Vector3(p.length*.12,0,p.length*.18),Vector3(p.length*.12,0,-p.length*.38)]
			2: corners = [Vector3(-p.length*.32,0,p.length*.14),Vector3(-p.length*.08,0,-p.length*.14),Vector3(p.length*.12,0,-p.length*.14),Vector3(p.length*.36,0,p.length*.14)]
		var path_length: float=0
		for i: int in range(corners.size()-1): path_length+=corners[i].distance_to(corners[i+1])
		for i: int in corners.size(): corners[i]*=p.length/path_length
		for i: int in range(corners.size()-1):
			var count: int = ceili(corners[i].distance_to(corners[i+1])/p.bay)
			for j: int in count: points.append(corners[i].lerp(corners[i+1],float(j)/count))
		points.append(corners[-1])
	else:
		var count: int = maxi(1,ceili(p.length/p.bay))
		for i: int in range(count+1):
			points.append(Vector3(lerpf(-p.length*.5,p.length*.5,float(i)/count),0,0))
	for i: int in points.size(): points[i].y = ground(points[i].x,p.slope)
	if not options.has("paths"): runs.append({"points":points,"closed":closed})
	if kind=="rack":
		var error: String=RackPath.prepare(runs,p.width)
		if not error.is_empty(): return {"error":error}
	return {"seed":seed_text.strip_edges(),"settings":p,"kind":kind,"points":points,"closed":closed,"runs":runs}

static func ground(x: float,slope: float) -> float:
	return .13+x*slope

static func build(data: Dictionary,with_lashings: bool=true) -> Node3D:
	if with_lashings:
		var cached: Node3D=Bake.restore(data)
		if cached!=null: return cached
	var prepared: Dictionary=_prepare_build(data,with_lashings)
	var lashings: RefCounted=prepared.lashings
	if lashings!=null:
		for i: int in lashings.joints.size(): lashings.process_joint(i)
		_attach_lashings(prepared.root,lashings)
	if with_lashings: Bake.store(prepared.root,data)
	return prepared.root

static func build_async(data: Dictionary,tree: SceneTree,progress: Callable) -> Node3D:
	var cached: Node3D=Bake.restore(data)
	if cached!=null: return cached
	var started: int=Time.get_ticks_usec()
	var prepared: Dictionary=_prepare_build(data,true)
	var profile: Dictionary={"skeleton_ms":(Time.get_ticks_usec()-started)/1000.0,"rope_ms":0.0,"normals_ms":0.0,"mesh_ms":0.0,"longest_slice_ms":0.0,"joints":0}
	var lashings: RefCounted=prepared.lashings
	if lashings!=null:
		profile.joints=lashings.joints.size()
		var start: int=Time.get_ticks_usec()
		for i: int in lashings.joints.size():
			if not progress.is_valid():
				prepared.root.free();return null # The editing scene closed during a yield.
			var joint_start: int=Time.get_ticks_usec()
			lashings.process_joint(i)
			profile.rope_ms+=(Time.get_ticks_usec()-joint_start)/1000.0
			if Time.get_ticks_usec()-start>=8000:
				var normals_start: int=Time.get_ticks_usec()
				lashings.complete_normals()
				profile.normals_ms+=(Time.get_ticks_usec()-normals_start)/1000.0
				profile.longest_slice_ms=maxf(profile.longest_slice_ms,(Time.get_ticks_usec()-start)/1000.0)
				progress.call(i+1,lashings.joints.size())
				await tree.process_frame
				start=Time.get_ticks_usec()
		progress.call(lashings.joints.size(),lashings.joints.size())
		await tree.process_frame
		if not progress.is_valid():
			prepared.root.free();return null
		var mesh_start: int=Time.get_ticks_usec()
		_attach_lashings(prepared.root,lashings)
		profile.mesh_ms=(Time.get_ticks_usec()-mesh_start)/1000.0
	prepared.root.set_meta("build_profile",profile)
	Bake.store(prepared.root,data)
	return prepared.root

static func _attach_lashings(root: Node3D,lashings: RefCounted) -> void:
	if lashings.vertices.is_empty(): return
	var rope: Material=Parts._source("binding")[0].mesh.surface_get_material(0)
	root.add_child(lashings.build(rope))
	Parts.shared_detail_bounds(root)

static func _prepare_build(data: Dictionary,with_lashings: bool) -> Dictionary:
	var parts := Parts.new()
	var lashings: RefCounted
	var p: Dictionary = data.settings
	var points: Array = data.points
	var rng := RandomNumberGenerator.new()
	rng.seed = data.seed.hash()
	if data.kind == "railing":
		for run: Dictionary in data.runs: _railing(parts,run.points,run.closed,p,rng)
	else:
		if with_lashings: lashings=Lashing.new()
		for run: Dictionary in data.runs: _rack(parts,run,p,rng,lashings)
	var root: Node3D = parts.build()
	root.set_meta("plan",data)
	return {"root":root,"lashings":lashings}

static func _rack(parts: RefCounted,run: Dictionary,p: Dictionary,rng: RandomNumberGenerator,lashings: RefCounted) -> void:
	var points: Array=run.points
	var frames: Array[Dictionary]=[]
	for i: int in points.size():
		var frame: Dictionary={"center":points[i],"side":run.offsets[i],"posts":[]}
		for side: float in [-1.0,1.0]:
			var foot: Vector3=_rack_at(frame,side*p.width*.5,-.045,p.slope)
			var top: Vector3=_rack_at(frame,side*p.width*.41,p.height,p.slope)
			frame.posts.append(_bamboo(parts,foot,top,1.3,rng))
			_binding(parts,top-Vector3.UP*.075,(top-foot).normalized())
		frame.bar=_bamboo(parts,_rack_at(frame,-p.width*.5-.12,p.height-.06,p.slope),_rack_at(frame,p.width*.5+.12,p.height-.06,p.slope),1.0,rng)
		frames.append(frame)
	var bays: Array=[]
	var count: int=points.size() if run.closed else points.size()-1
	for i: int in count:
		var next: int=(i+1)%points.size()
		var bars: Array[Dictionary]=[]
		for z: float in [-.41,.41,-.22,0,.22]:
			var outer: bool=absf(z)>.3
			var height: float=p.height+(-.066 if outer else .06)
			var a: Vector3=_rack_at(frames[i],z*p.width,height,p.slope)
			var b: Vector3=_rack_at(frames[next],z*p.width,height,p.slope)
			var along: Vector3=(b-a).normalized()
			var reach: Vector3=along*(.17/Vector2(along.x,along.z).length())
			if not run.closed:
				if i==0: a-=reach
				if next==points.size()-1: b+=reach
			bars.append(_bamboo(parts,a,b,1.1 if outer else .58,rng))
		bays.append(bars)
		for side: float in [-1.0,1.0]:
			var low: Vector3=_rack_at(frames[i],side*p.width*.455,p.height*.52,p.slope)
			var high: Vector3=_rack_at(frames[next],side*p.width*.42,p.height-.18,p.slope)
			_bamboo(parts,low,high,.80,rng)
			for at: Vector3 in [low,high]: _binding(parts,at,Vector3.UP)
	for i: int in count:
		var next: int=(i+1)%points.size()
		var roof_count: int=maxi(1,ceili(points[i].distance_to(points[next])/.38))
		for j: int in roof_count:
			var t: float=float(j)/roof_count
			var frame: Dictionary={"center":points[i].lerp(points[next],t),"side":run.offsets[i].lerp(run.offsets[next],t)}
			var support: Dictionary=frames[i] if j==0 else {}
			var previous: Array=bays[posmod(i-1,count)] if j==0 and (i>0 or run.closed) else []
			_rack_roof(parts,frame,p,rng,lashings,bays[i],support,previous)
	if not run.closed and not frames.is_empty():
		_rack_roof(parts,frames[-1],p,rng,lashings,bays[-1],frames[-1],[])

static func _rack_at(frame: Dictionary,lateral: float,height: float,slope: float) -> Vector3:
	var x: float=frame.center.x+frame.side.x*lateral
	return Vector3(x,ground(x,slope)+height,frame.center.z+frame.side.y*lateral)

static func _rack_roof(parts: RefCounted,frame: Dictionary,p: Dictionary,rng: RandomNumberGenerator,lashings: RefCounted,bars: Array,support: Dictionary,previous: Array) -> void:
	var cross_bar: Dictionary=_bamboo(parts,_rack_at(frame,-p.width*.5-.12,p.height+.01,p.slope),_rack_at(frame,p.width*.5+.12,p.height+.01,p.slope),.68,rng)
	if lashings==null: return
	var offsets: Array[float]=[-.41,.41,-.22,0,.22]
	for index: int in offsets.size():
		var z: float=offsets[index]
		var outer: bool=absf(z)>.3
		var cross_at: Vector3=_rack_at(frame,z*p.width,p.height+.01,p.slope)
		var long_at: Vector3=_rack_at(frame,z*p.width,p.height+(-.066 if outer else .06),p.slope)
		var poles: Array[Dictionary]=[cross_bar,bars[index]]
		var along: Vector3=bars[index].axis
		if not previous.is_empty():
			poles.append(previous[index]); along=(along+previous[index].axis).normalized()
		var posts: Array[Dictionary]=[]
		if not support.is_empty():
			poles.append(support.bar)
			if outer: posts.append(support.posts[0 if z<0 else 1])
		lashings.queue_joint(poles,(cross_at+long_at)*.5,along,posts)

static func _railing(parts: RefCounted,points: Array,closed: bool,p: Dictionary,rng: RandomNumberGenerator) -> void:
	for i: int in points.size():
		var before: int = posmod(i-1,points.size()) if closed else maxi(0,i-1)
		var after: int = (i+1)%points.size() if closed else mini(i+1,points.size()-1)
		var along: Vector3=points[after]-points[before]
		along.y=0
		var basis := Basis(Quaternion(Vector3.BACK,along.normalized())).scaled_local(Vector3(1,p.height/.9,1))
		# A half turn changes grain/edge wear on the symmetric solid post.
		basis=basis*Basis(Vector3.UP,rng.randi_range(0,1)*PI)
		parts.add("fence_post",Transform3D(basis,points[i]),"near")
		parts.add("fence_post_low",Transform3D(basis,points[i]),"far")
	for i: int in range(points.size() if closed else points.size()-1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[(i+1)%points.size()]
		for h: float in [.29,.79]:
			_fence_member(parts,a+Vector3.UP*p.height*h,b+Vector3.UP*p.height*h)
		var heights := Vector2(p.height*.29+.06,p.height*.79-.06)
		if i%2!=0: heights=Vector2(heights.y,heights.x)
		_fence_member(parts,a+Vector3.UP*heights.x,b+Vector3.UP*heights.y,.64)

static func _fence_member(parts: RefCounted,a: Vector3,b: Vector3,thickness: float=1.0) -> void:
	var axis: Vector3=(b-a).normalized()
	# Both end caps remain inside the post's solid 0.17m section at every turn.
	parts.span("fence_rail",a+axis*.035,b-axis*.035,thickness)

static func _bamboo(parts: RefCounted,a: Vector3,b: Vector3,thickness: float,rng: RandomNumberGenerator) -> Dictionary:
	parts.span("bamboo",a,b,thickness,"near")
	parts.span("bamboo_low",a,b,thickness,"far")
	var length: float = a.distance_to(b)
	var count: int = maxi(1,roundi(length/.32))
	var axis: Vector3 = (b-a).normalized()
	for i: int in range(1,count):
		var t: float = (i+rng.randf_range(-.10,.10))/count
		var basis := Basis(Quaternion(Vector3.BACK,axis)).scaled_local(Vector3(thickness,thickness,1))
		parts.add("node",Transform3D(basis,a.lerp(b,t)),"near")
	return {"center":(a+b)*.5,"axis":axis,"radius":.043*thickness,
		"a":a,"b":b,"pose":Transform3D(Basis(Quaternion(Vector3.BACK,axis)).scaled_local(Vector3(thickness,thickness,length)),(a+b)*.5)}

static func _binding(parts: RefCounted,at: Vector3,axis: Vector3) -> void:
	var basis := Basis(Quaternion(Vector3.BACK,axis))
	parts.add("binding",Transform3D(basis,at),"near")
