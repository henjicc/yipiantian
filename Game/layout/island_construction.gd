extends RefCounted
## Persisted island and structure parameters. Brush stamps use world XZ coordinates.
const IslandSpace = preload("res://layout/island_space.gd")
const Buildings = preload("res://layout/building_layout.gd")
const BRIDGE_STYLES: Array[String] = ["平桥", "拱桥"]
const CELL: float = IslandSpace.CELL
const MAX_PATCHES: int = 256
const BRUSH_SIZE: float = 1.5
const Flocks=preload("res://layout/flock_layout.gd")
const RackPath=preload("res://scenes/procedural_lab/rack_path.gd")
const DrawPath=preload("res://scenes/procedural_lab/railing_path.gd")

static func initial() -> Dictionary:
	return {"land":[],"east_land":[],"trellis":[],"trellis_paths":[],"trellis_bay":1.2,"bridge":[],"flocks":Flocks.initial(),"buildings":Buildings.initial()}

static func numbers(value: Variant, count: int) -> bool:
	if not value is Array or value.size()!=count: return false
	for item: Variant in value:
		if not (item is int or item is float) or not is_finite(float(item)): return false
	return true

static func valid(data: Variant) -> bool:
	if not data is Dictionary or data.size()!=8 or not Buildings.valid(data.get("buildings")): return false
	for key: String in ["land","east_land"]:
		if not data.get(key) is Array or data[key].size()>MAX_PATCHES: return false
	for patch: Variant in data.land+data.east_land:
		if not numbers(patch,4) and not (numbers(patch,5) and patch[4]==-1): return false
		if absf(patch[0])>30 or absf(patch[1])>30 or patch[2]<CELL or patch[3]<CELL or patch[2]>5 or patch[3]>5: return false
		for n: float in patch:
			if absf(n/CELL-roundf(n/CELL))>.0001: return false
	if not data.get("trellis") is Array or not data.get("bridge") is Array: return false
	if not data.trellis.is_empty():
		if not numbers(data.trellis,6): return false
		if data.trellis[0]<2 or data.trellis[0]>6 or data.trellis[1]<.8 or data.trellis[1]>2 or data.trellis[2]<1.6 or data.trellis[2]>3: return false
		if absf(data.trellis[3])>24 or absf(data.trellis[4])>24 or data.trellis[5]<-180 or data.trellis[5]>=180: return false
	if not _valid_trellis_paths(data.get("trellis_paths"),data.get("trellis_bay"),data.trellis): return false
	if not data.bridge.is_empty():
		if not numbers(data.bridge,6) and not numbers(data.bridge,7): return false
		if float(data.bridge[5]) not in [0.0,1.0]: return false
		if data.bridge.size()==7 and (data.bridge[6]<.35 or data.bridge[6]>1.2): return false
		for i: int in 4:
			if absf(data.bridge[i])>24: return false
		if data.bridge[4]<.8 or data.bridge[4]>1.8: return false
		var distance: float=Vector2(data.bridge[0],data.bridge[1]).distance_to(Vector2(data.bridge[2],data.bridge[3]))
		if distance<2 or distance>9: return false
	return Flocks.valid(data.get("flocks"))

static func _valid_trellis_paths(value: Variant,bay: Variant,parameters: Array) -> bool:
	if not value is Array or value.size()>32 or not _is_finite_number(bay) or bay<.8 or bay>1.8: return false
	if value.is_empty(): return true
	var width: float=1.25 if parameters.is_empty() else parameters[1]
	var total: float=0.0
	var runs: Array=[]
	for entry: Variant in value:
		if not entry is Dictionary or entry.size()!=2 or not entry.get("points") is Array or not entry.get("closed") is bool: return false
		if entry.points.size()<2 or entry.points.size()>256: return false
		var points: Array[Vector3]=[]
		var flat: Array[Vector2]=[]
		for pair: Variant in entry.points:
			if not numbers(pair,2) or absf(pair[0])>30 or absf(pair[1])>30: return false
			points.append(Vector3(pair[0],0,pair[1]))
			flat.append(Vector2(pair[0],pair[1]))
		var fitted: Dictionary=DrawPath.constrain(flat,entry.closed,bay,"rack",width-.32)
		if fitted.has("error") or fitted.get("adjusted",false): return false
		for i: int in (points.size() if entry.closed else points.size()-1): total+=points[i].distance_to(points[(i+1)%points.size()])
		runs.append({"points":points,"closed":entry.closed})
	if total>80.0: return false
	return RackPath.prepare(runs,width-.32).is_empty()

static func _is_finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func rectangle(values: Array) -> PackedVector2Array:
	return IslandSpace.rectangle(Vector2(values[0],values[1]), Vector2(values[2],values[3]))

static func brush_cell(point: Vector2) -> Vector2:
	# Ray/plane round trips must not switch cells at a numerical grid boundary.
	return Vector2(IslandSpace.cell_at(point.snapped(Vector2.ONE*.0001)))*CELL

static func paint(land: Array, outline: PackedVector2Array, point: Vector2, erase: bool=false, local_from_world: Transform2D=Transform2D.IDENTITY) -> PackedVector2Array:
	var cell: Vector2=brush_cell(point)
	var stamp: Array=[cell.x-CELL,cell.y-CELL,BRUSH_SIZE,BRUSH_SIZE]
	if erase: stamp.append(-1)
	if absf(stamp[0])>30 or absf(stamp[1])>30 or land.size()>=MAX_PATCHES: return outline
	var polygon: PackedVector2Array=local_from_world*rectangle(stamp)
	if erase:
		if not IslandSpace.overlaps(polygon,outline): return outline
	elif IslandSpace.supported(polygon,outline): return outline
	var merged: PackedVector2Array=land_outline(outline,[stamp],local_from_world)
	if not merged.is_empty():
		land.append(stamp)
		return merged
	return outline

static func nearest_edge(point: Vector2, outline: PackedVector2Array) -> Vector2:
	var nearest:=Vector2.INF;var distance: float=INF
	for i: int in outline.size():
		var p: Vector2=Geometry2D.get_closest_point_to_segment(point,outline[i],outline[(i+1)%outline.size()])
		if point.distance_squared_to(p)<distance: nearest=p;distance=point.distance_squared_to(p)
	return nearest

static func clear_water(point: Vector2, outline: PackedVector2Array, clearance: float) -> Vector2:
	for step: int in 8:
		var nearest: Vector2=nearest_edge(point,outline)
		var inside: bool=Geometry2D.is_point_in_polygon(point,outline)
		if not inside and nearest.distance_to(point)>=clearance-.01: break
		var direction: Vector2=(nearest-point if inside else point-nearest).normalized()
		if direction==Vector2.ZERO: direction=nearest.normalized()
		point=nearest+direction*(clearance+.05)
	return point

static func land_outline(original: PackedVector2Array, patches: Array, local_from_world: Transform2D=Transform2D.IDENTITY) -> PackedVector2Array:
	var outline: PackedVector2Array=original.duplicate()
	for values: Array in patches:
		var patch: PackedVector2Array=local_from_world*rectangle(values)
		# Require area overlap, not a point/edge touch which leaves a fragile neck.
		if Geometry2D.intersect_polygons(outline,patch).is_empty(): return PackedVector2Array()
		# Ordered subtractive stamps can trim the authored island, and later
		# additive stamps can fill the same shore again. Holes and split islands
		# return multiple contours and are outside this land tool's contract.
		var merged: Array[PackedVector2Array]=Geometry2D.clip_polygons(outline,patch) if values.size()==5 else Geometry2D.merge_polygons(outline,patch)
		if merged.size()!=1: return PackedVector2Array()
		outline=merged[0]
	if Geometry2D.is_polygon_clockwise(outline): outline.reverse()
	return outline

static func trellis_size(plan: RefCounted) -> Vector3:
	var v: Array=plan.construction.trellis
	return Vector3(4.65,1.25,2.2) if v.is_empty() else Vector3(v[0],v[1],v[2])

static func trellis_yaw(plan: RefCounted) -> float:
	return 0.0 if plan.construction.trellis.is_empty() else float(plan.construction.trellis[5])

static func trellis_pose(plan: RefCounted) -> Transform3D:
	return Transform3D(Basis(Vector3.UP,deg_to_rad(trellis_yaw(plan))),plan.anchors.trellis)

static func trellis_parameters(plan: RefCounted) -> Array:
	var size: Vector3=trellis_size(plan)
	return [size.x,size.y,size.z,plan.anchors.trellis.x,plan.anchors.trellis.z,trellis_yaw(plan)]

static func trellis_runs(plan: RefCounted) -> Array:
	var paths: Array=plan.construction.trellis_paths
	if not paths.is_empty(): return paths
	var length: float=trellis_size(plan).x-.33
	var count: int=ceili(length/float(plan.construction.trellis_bay))
	var points: Array=[]
	for i: int in count+1: points.append([0.0,lerpf(-length*.5,length*.5,float(i)/count)])
	return [{"points":points,"closed":false}]

static func trellis_footprint(plan: RefCounted) -> PackedVector2Array:
	var size: Vector3=trellis_size(plan)
	# Foot centres inset from the roof, plus the actual bamboo post diameter.
	if plan.construction.trellis_paths.is_empty(): return IslandSpace.footprint(Vector2(size.y-.19,size.x-.20),trellis_pose(plan))
	return _trellis_bounds(trellis_footprints(plan))

static func trellis_footprints(plan: RefCounted) -> Array[PackedVector2Array]:
	return _trellis_strips(plan,trellis_size(plan).y-.19)

static func trellis_bed_footprint(plan: RefCounted) -> PackedVector2Array:
	var size: Vector3=trellis_size(plan)
	if plan.construction.trellis_paths.is_empty(): return IslandSpace.footprint(Vector2(size.y+.08,size.x+.08),trellis_pose(plan))
	return _trellis_bounds(trellis_bed_footprints(plan))

static func trellis_bed_footprints(plan: RefCounted) -> Array[PackedVector2Array]:
	return _trellis_strips(plan,trellis_size(plan).y+.08)

static func _trellis_strips(plan: RefCounted,width: float) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array]=[]
	var pose: Transform3D=trellis_pose(plan)
	for run: Dictionary in trellis_runs(plan):
		for i: int in (run.points.size() if run.closed else run.points.size()-1):
			var a:=Vector2(run.points[i][0],run.points[i][1])
			var b:=Vector2(run.points[(i+1)%run.points.size()][0],run.points[(i+1)%run.points.size()][1])
			var side:=Vector2(-(b-a).y,(b-a).x).normalized()*width*.5
			var polygon:=PackedVector2Array()
			for p: Vector2 in [a+side,b+side,b-side,a-side]:
				var world: Vector3=pose*Vector3(p.x,0,p.y)
				polygon.append(Vector2(world.x,world.z))
			result.append(polygon)
	return result

static func _trellis_bounds(polygons: Array[PackedVector2Array]) -> PackedVector2Array:
	var bounds:=Rect2(polygons[0][0],Vector2.ZERO)
	for polygon: PackedVector2Array in polygons:
		for point: Vector2 in polygon: bounds=bounds.expand(point)
	return IslandSpace.rectangle(bounds.position,bounds.size)

static func trellis_flower_center(plan: RefCounted) -> Vector3:
	var size: Vector3=trellis_size(plan)
	var pose: Transform3D=trellis_pose(plan)
	var candidates: Array[Vector3]=[]
	if not plan.construction.trellis_paths.is_empty():
		for run: Dictionary in trellis_runs(plan):
			for i: int in (run.points.size() if run.closed else run.points.size()-1):
				var a:=Vector2(run.points[i][0],run.points[i][1])
				var b:=Vector2(run.points[(i+1)%run.points.size()][0],run.points[(i+1)%run.points.size()][1])
				var middle: Vector2=(a+b)*.5
				var side:=Vector2(-(b-a).y,(b-a).x).normalized()
				for sign: float in [1.0,-1.0]:
					var point: Vector2=middle+side*sign*(size.y*.5+.55)
					candidates.append(pose*Vector3(point.x,0,point.y))
	for side: float in [-1.0,1.0]:
		for end: float in [1.0,-1.0,0.0]:
			candidates.append(pose*Vector3(side*(size.y*.5+.55),0,end*minf(1.55,size.x*.5-.65)))
	for end: float in [1.0,-1.0]: candidates.append(pose*Vector3(0,0,end*(size.x*.5+.6)))
	for at: Vector3 in candidates:
		var roots: PackedVector2Array=IslandSpace.rectangle(Vector2(at.x,at.z)-Vector2.ONE*.36,Vector2.ONE*.72)
		if plan.supporting_island(roots)<0: continue
		var occupied: bool=false
		for i: int in plan.fields.size():
			if IslandSpace.overlaps(roots,plan.field_polygon(i,.12)): occupied=true;break
		if not occupied: return at
	return candidates[0]

static func bridge_points(plan: RefCounted) -> Array[Vector3]:
	var v: Array=plan.construction.bridge
	if not v.is_empty(): return [Vector3(v[0],plan.ground_height,v[1]),Vector3(v[2],plan.ground_height+plan.anchors.east_bank.y,v[3])]
	var pose:=Transform3D(Basis(Vector3.UP,deg_to_rad(plan.angles.bridge)),plan.anchors.bridge)
	var a: Vector3=pose*Vector3(-2.6,0,0);var b: Vector3=pose*Vector3(2.6,0,0)
	a.y=plan.ground_height;b.y=plan.ground_height+plan.anchors.east_bank.y
	return [a,b]

static func bridge_style(plan: RefCounted) -> int:
	return 1 if plan.construction.bridge.is_empty() else int(plan.construction.bridge[5])

static func bridge_parameters(plan: RefCounted) -> Array:
	if not plan.construction.bridge.is_empty():
		var values: Array=plan.construction.bridge.duplicate()
		if values.size()==6: values.append(.65)
		return values
	var ends: Array[Vector3]=bridge_points(plan)
	return [ends[0].x,ends[0].z,ends[1].x,ends[1].z,1.2,bridge_style(plan),.65]

static func bridge_crown(ends: Array[Vector3]) -> float:
	return maxf(.42,maxf(ends[0].y,ends[1].y)+.22)

static func bridge_profile(ends: Array[Vector3], style: int, t: float) -> Vector3:
	var point: Vector3=ends[0].lerp(ends[1],t)
	var crown: float=bridge_crown(ends)
	if style==1: point.y+=sin(PI*t)*(crown-(ends[0].y+ends[1].y)*.5)
	else:
		if t<.3: point.y=lerpf(ends[0].y,crown,t/.3)
		elif t>.7: point.y=lerpf(crown,ends[1].y,(t-.7)/.3)
		else: point.y=crown
	return point

static func bridge_approaches(plan: RefCounted) -> Array[PackedVector2Array]:
	var ends: Array[Vector3]=bridge_points(plan)
	var direction:=Vector3(ends[1].x-ends[0].x,0,ends[1].z-ends[0].z).normalized()
	var basis:=Basis(Vector3.UP,atan2(-direction.z,direction.x))
	var width: float=bridge_parameters(plan)[4]+.16
	return [IslandSpace.footprint(Vector2(.6,width),Transform3D(basis,ends[0]-direction*.3)),IslandSpace.footprint(Vector2(.6,width),Transform3D(basis,ends[1]+direction*.3))]

static func bridge_issue(plan: RefCounted) -> String:
	if plan.construction.bridge.is_empty(): return ""
	var ends: Array[Vector3]=bridge_points(plan)
	var east: PackedVector2Array=bridge_support(plan,1)
	var main: PackedVector2Array=bridge_support(plan,0)
	var horizontal:=Vector2(ends[1].x-ends[0].x,ends[1].z-ends[0].z)
	var crown: float=bridge_crown(ends)
	var rise: float=absf(ends[1].y-ends[0].y)+PI*(crown-(ends[0].y+ends[1].y)*.5) if bridge_style(plan)==1 else maxf(crown-ends[0].y,crown-ends[1].y)/.3
	if rise/horizontal.length()>.5: return "两岸高差太大，请拉长桥梁或改用平桥。"
	var approaches: Array[PackedVector2Array]=bridge_approaches(plan)
	var approach_a: PackedVector2Array=approaches[0];var approach_b: PackedVector2Array=approaches[1]
	if not IslandSpace.supported(approach_a,main): return "左桥头需要完整落在主岛平地上"
	if not IslandSpace.supported(approach_b,east): return "右桥头需要完整落在对岸平地上"
	return ""

static func bridge_support(plan: RefCounted, end: int) -> PackedVector2Array:
	return plan.plateau(end)

static func snap_bridge_end(plan: RefCounted, point: Vector2, end: int, width: float) -> Vector2:
	var inset: Array[PackedVector2Array]=Geometry2D.offset_polygon(bridge_support(plan,end),-width*.5-.12)
	var nearest: Vector2=point;var distance: float=.75
	for polygon: PackedVector2Array in inset:
		if Geometry2D.is_point_in_polygon(point,polygon): return point
		for i: int in polygon.size():
			var candidate: Vector2=Geometry2D.get_closest_point_to_segment(point,polygon[i],polygon[(i+1)%polygon.size()])
			if point.distance_to(candidate)<distance: nearest=candidate;distance=point.distance_to(candidate)
	return nearest

static func bridge_rail_height(plan: RefCounted) -> float:
	return .65 if plan.construction.bridge.size()<7 else float(plan.construction.bridge[6])

static func bridge_handles(plan: RefCounted) -> Array[Vector3]:
	var ends: Array[Vector3]=bridge_points(plan)
	var direction: Vector3=(ends[1]-ends[0]).normalized()
	var side: Vector3=Vector3.UP.cross(direction).normalized()
	var middle: Vector3=bridge_profile(ends,bridge_style(plan),.5)+Vector3.UP*.12
	var half_width: float=bridge_parameters(plan)[4]*.5+.16
	return [ends[0]+Vector3.UP*.12,ends[1]+Vector3.UP*.12,middle+side*half_width,middle-side*half_width]
