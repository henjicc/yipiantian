extends RefCounted
## Ground-space fitting. Keep buildable details; relax unsupported bends locally.
const RackPath = preload("res://scenes/procedural_lab/rack_path.gd")
const TOLERANCE: float = .12
const MIN_EDGE: float = .28
const MAX_LENGTH: float = 80.0

static func fit(stroke: Array, bay: float, kind: String="railing", width: float=1.8,minimum: float=.65) -> Dictionary:
	var raw: Array[Vector2] = []
	for value: Variant in stroke:
		var point := Vector2(value[0],value[1])
		if not point.is_finite(): return {"error":"路径含有无效坐标"}
		if raw.is_empty() or raw[-1].distance_to(point) >= .04: raw.append(point)
	if raw.size() < 2: return {"error":"线太短，请画长一些"}
	var length: float = 0
	for i: int in range(raw.size()-1): length += raw[i].distance_to(raw[i+1])
	if length < minimum: return {"error":"线太短，请画长一些"}
	if length > MAX_LENGTH: return {"error":"本次路径过长，请分段绘制"}
	var closed: bool = length > 2.0 and raw[0].distance_to(raw[-1]) < .45
	if closed: raw[-1] = raw[0]
	var corners: Array[Vector2] = _simplify(raw)
	if closed: corners.pop_back()
	# Tiny residual corners cannot hold distinct solid posts. Merge them before
	# subdividing spans, including the closing seam.
	var changed: bool = true
	while changed and corners.size() > (3 if closed else 2):
		changed = false
		for i: int in range(corners.size() if closed else corners.size()-1):
			var next: int = (i+1)%corners.size()
			if corners[i].distance_to(corners[next]) < MIN_EDGE:
				corners.remove_at(i if next == corners.size()-1 or next == 0 else next)
				changed = true
				break
	return constrain(corners,closed,bay,kind,width)

static func constrain(corners: Array[Vector2],closed: bool,bay: float,kind: String,width: float,locked_prefix: int=0) -> Dictionary:
	if corners.size()<2: return {"error":"线太短，请画长一些"}
	for point: Vector2 in corners:
		if not point.is_finite(): return {"error":"路径含有无效坐标"}
	var original: Dictionary = _checked(corners,closed,bay,kind,width)
	if not original.has("error"): return original
	# Sample by distance before relaxation so input event rate cannot bias a bend.
	# Stop at the first feasible shape: already buildable portions change least.
	var spacing: float = minf(bay,.65 if kind=="rack" else .4)
	var fixed: Array[Vector2]=corners.slice(0,maxi(0,locked_prefix-1))
	var loop: bool=closed and fixed.is_empty()
	var curve: Array[Vector2] = _resample(corners.slice(fixed.size()),loop,spacing)
	for iteration: int in 160:
		var next: Array[Vector2] = curve.duplicate()
		for i: int in range(0 if loop else 1,curve.size() if loop else curve.size()-1):
			next[i]=curve[i].lerp((curve[posmod(i-1,curve.size())]+curve[(i+1)%curve.size()])*.5,.5)
		curve=next
		# Wider spacing gives a wide rack room on the inside of a bend. Try it
		# before further moving the route, while still checking the 30 degree turn.
		for step: float in ([spacing,minf(bay,1.0),bay] if kind=="rack" else [spacing]):
			var candidate: Array[Vector2] = fixed.duplicate()
			candidate.append_array(_resample(curve,loop,step))
			var checked: Dictionary = _checked(candidate,closed,bay,kind,width)
			if not checked.has("error"):
				checked.adjusted=true
				return checked
	# A retraced hairpin / tiny loop cannot hold a strip. Keep its longest useful
	# direction instead of producing intersecting bamboo or asking for a redraw.
	if locked_prefix>0: return {"error":"保留已绘制路径"}
	var ends: Array[Vector2] = [corners[0],corners[-1]]
	if closed or ends[0].distance_to(ends[1])<MIN_EDGE:
		for a: Vector2 in corners:
			for b: Vector2 in corners:
				if a.distance_squared_to(b)>ends[0].distance_squared_to(ends[1]): ends=[a,b]
	var fallback: Dictionary = _checked(ends,false,bay,kind,width)
	if not fallback.has("error"): fallback.adjusted=true
	return fallback

static func _checked(corners: Array[Vector2],closed: bool,bay: float,kind: String,width: float) -> Dictionary:
	var result: Dictionary = layout(corners,closed,bay)
	if result.has("error") or kind!="rack": return result
	var points: Array[Vector3] = []
	for point: Vector2 in result.points: points.append(Vector3(point.x,0,point.y))
	var error: String = RackPath.prepare([{"points":points,"closed":closed}],width)
	return result if error.is_empty() else {"error":error}

static func _resample(points: Array[Vector2],closed: bool,spacing: float) -> Array[Vector2]:
	var lengths: Array[float] = [0.0]
	var edges: int = points.size() if closed else points.size()-1
	for i: int in edges: lengths.append(lengths[-1]+points[i].distance_to(points[(i+1)%points.size()]))
	var count: int = maxi(3 if closed else 1,floori(lengths[-1]/spacing))
	var result: Array[Vector2] = []
	var edge: int = 0
	for i: int in range(count if closed else count+1):
		var distance: float = lengths[-1]*float(i)/count
		while edge<edges-1 and lengths[edge+1]<distance: edge+=1
		result.append(points[edge].lerp(points[(edge+1)%points.size()],clampf((distance-lengths[edge])/maxf(.000001,lengths[edge+1]-lengths[edge]),0,1)))
	return result

static func layout(corners: Array[Vector2],closed: bool,bay: float) -> Dictionary:
	var edges: int = corners.size() if closed else corners.size()-1
	if corners.size() < 2: return {"error":"线太短，请画长一些"}
	if closed and corners.size() < 3: return {"error":"围栏范围太小，请画大一些"}
	for i: int in edges:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i+1)%corners.size()]
		if a.distance_to(b) < MIN_EDGE: return {"error":"转角太挤，请画宽一些"}
		if closed or i > 0:
			var incoming: Vector2 = (a-corners[posmod(i-1,corners.size())]).normalized()
			if incoming.dot((b-a).normalized()) < -.8:
				return {"error":"回折太急，请把转弯画宽一些"}
		for j: int in range(i+2,edges):
			if closed and i == 0 and j == edges-1: continue
			var c: Vector2 = corners[j]
			var d: Vector2 = corners[(j+1)%corners.size()]
			if _segments_near(a,b,c,d): return {"error":"路径交叉或靠得太近，请重新画线"}
	var points: Array[Vector2] = []
	var length: float = 0
	for i: int in edges:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i+1)%corners.size()]
		length += a.distance_to(b)
		var count: int = maxi(1,ceili(a.distance_to(b)/bay))
		for j: int in count: points.append(a.lerp(b,float(j)/count))
	if not closed: points.append(corners[-1])
	return {"points":points,"closed":closed,"length":length}

static func _simplify(points: Array[Vector2]) -> Array[Vector2]:
	var furthest: int = -1
	var distance: float = TOLERANCE
	for i: int in range(1,points.size()-1):
		var gap: float = _distance(points[i],points[0],points[-1])
		if gap > distance: distance=gap; furthest=i
	if furthest < 0: return [points[0],points[-1]]
	var left: Array[Vector2] = _simplify(points.slice(0,furthest+1))
	left.pop_back()
	left.append_array(_simplify(points.slice(furthest)))
	return left

static func _distance(point: Vector2,a: Vector2,b: Vector2) -> float:
	var delta: Vector2 = b-a
	var t: float = clampf((point-a).dot(delta)/maxf(delta.length_squared(),.000001),0,1)
	return point.distance_to(a+delta*t)

static func _segments_near(a: Vector2,b: Vector2,c: Vector2,d: Vector2) -> bool:
	if Geometry2D.segment_intersects_segment(a,b,c,d) != null: return true
	return minf(minf(_distance(a,c,d),_distance(b,c,d)),minf(_distance(c,a,b),_distance(d,a,b))) < .22
