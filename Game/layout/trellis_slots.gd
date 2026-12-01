extends RefCounted
## Root identities follow the fitted route, not the ordinal of a regenerated bay.
const Construction=preload("res://layout/island_construction.gd")
const IslandSpace=preload("res://layout/island_space.gd")
const FIELD_ID: String="trellis"
static func slots(plan: RefCounted) -> Dictionary:
	var result: Dictionary={}
	var values: Dictionary=placements(plan)
	for id: String in values: result[id]=values[id].position
	return result

static func placements(plan: RefCounted) -> Dictionary:
	var size: Vector3=Construction.trellis_size(plan)
	var result: Dictionary={}
	for run: Dictionary in Construction.trellis_runs(plan):
		var points: Array=run.points
		for i: int in (points.size() if run.closed else points.size()-1):
			var a:=Vector2(points[i][0],points[i][1])
			var b:=Vector2(points[(i+1)%points.size()][0],points[(i+1)%points.size()][1])
			if a.distance_to(b)<.65: continue
			var middle: Vector2=(a+b)*.5
			var side_vector:=Vector2(-(b-a).y,(b-a).x).normalized()
			var canonical: int=1 if a.x<b.x or (is_equal_approx(a.x,b.x) and a.y<b.y) else -1
			var preferred: int=-canonical
			var sides: Array=[-1,1] if size.y>=1.2 else ([preferred] if _root_has_space(plan,middle+side_vector*preferred*(size.y*.5-.10)) else [-preferred])
			for side: int in sides:
				# The path editor may reverse a run when continuing from its first post.
				# Name the physical side in a canonical segment direction.
				var id: String="root_%d_%d_%s"%[roundi(middle.x*100),roundi(middle.y*100),"l" if side*canonical<0 else "r"]
				var at: Vector2=middle+side_vector*side*(size.y*.5-.10)
				var inward: Vector2=-side_vector*side
				var point:=Vector3(at.x,.045,at.y)
				var crowded: bool=false
				for previous: Dictionary in result.values():
					if previous.position.distance_to(point)<.38: crowded=true;break
				if crowded or not _root_has_space(plan,at): continue
				result[id]={"position":point,"angle":atan2(-inward.y,inward.x),"side":side,"middle":middle,"a":a,"b":b}
	return result

static func _root_has_space(plan: RefCounted,at: Vector2) -> bool:
	var pose: Transform3D=Construction.trellis_pose(plan)
	var world: Vector3=pose*Vector3(at.x,0,at.y)
	var patch: PackedVector2Array=IslandSpace.rectangle(Vector2(world.x,world.z)-Vector2.ONE*.16,Vector2.ONE*.32)
	if plan.supporting_island(patch)<0: return false
	for i: int in plan.fields.size():
		if IslandSpace.overlaps(patch,plan.field_polygon(i,.08)): return false
	return true

static func soil_height(point: Vector3,size: Vector3) -> float:
	return .045

static func definition(plan: RefCounted) -> Dictionary:
	return {"id":FIELD_ID,"cells":slots(plan).keys()}
