extends RefCounted
## A bamboo rack is a strip of straight bays with shared, gently turning frames.
const MAX_TURN: float = PI/6.0

static func prepare(runs: Array,width: float) -> String:
	var cells: Array[Dictionary]=[]
	for r: int in runs.size():
		var run: Dictionary=runs[r]
		var points: Array=run.points
		var offsets: Array[Vector2]=[]
		for i: int in points.size():
			var a: Vector3=points[i]-points[posmod(i-1,points.size())]
			var b: Vector3=points[(i+1)%points.size()]-points[i]
			if not run.closed:
				if i==0: a=b
				if i==points.size()-1: b=a
			var incoming := Vector2(a.x,a.z).normalized()
			var outgoing := Vector2(b.x,b.z).normalized()
			if absf(incoming.angle_to(outgoing))>MAX_TURN+.0001:
				return "竹架接头转向超出结构范围"
			var side := Vector2(-incoming.y,incoming.x)+Vector2(-outgoing.y,outgoing.x)
			side=side.normalized()
			offsets.append(side/side.dot(Vector2(-outgoing.y,outgoing.x)))
		run.offsets=offsets
		var count: int=points.size() if run.closed else points.size()-1
		for i: int in count:
			var j: int=(i+1)%points.size()
			var a := Vector2(points[i].x,points[i].z)
			var b := Vector2(points[j].x,points[j].z)
			var forward: Vector2=(b-a).normalized()
			var half: float=width*.5+.12
			var left_a: Vector2=a+offsets[i]*half
			var left_b: Vector2=b+offsets[j]*half
			var right_a: Vector2=a-offsets[i]*half
			var right_b: Vector2=b-offsets[j]*half
			if minf((left_b-left_a).dot(forward),(right_b-right_a).dot(forward))<.22:
				return "竹架内侧太挤，请减小架宽或把弯画宽一些"
			if not run.closed:
				if i==0: left_a-=forward*.17; right_a-=forward*.17
				if j==points.size()-1: left_b+=forward*.17; right_b+=forward*.17
			var polygon := PackedVector2Array([left_a,left_b,right_b,right_a])
			for previous: Dictionary in cells:
				if previous.run==r and (previous.index==i-1 or (run.closed and previous.index==0 and i==count-1)): continue
				if _overlap(polygon,previous.polygon):
					return "竹架相互重叠，请拉开距离或减小架宽"
			cells.append({"run":r,"index":i,"polygon":polygon})
	return ""

static func _overlap(a: PackedVector2Array,b: PackedVector2Array) -> bool:
	for i: int in a.size():
		if Geometry2D.is_point_in_polygon(a[i],b): return true
		for j: int in b.size():
			if Geometry2D.segment_intersects_segment(a[i],a[(i+1)%a.size()],b[j],b[(j+1)%b.size()])!=null: return true
	return Geometry2D.is_point_in_polygon(b[0],a)
