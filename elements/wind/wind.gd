class_name Wind
extends RefCounted
## The physics of moving air, shared by whatever makes wind (the Gust spell)
## and whatever feels it (ElementWorld pushes bodies with it).
##
## A JET is a round turbulent jet blown from a nozzle (the palm): its
## centreline speed stays at the nozzle speed U0 for `core` metres, then
## falls as U0 * core / x (the jet entrains still air, so the same momentum
## is spread over more and more air); across the jet the speed falls off as
## a Gaussian of half-width b(x) = nozzle + x * tan(spread). Past 70 % of
## `reach` it fades out, and it only exists up to `front` (a new jet takes
## time to blow outward).
##
## A body in moving air feels drag F = 1/2 rho Cd A |w| w, w = air velocity
## minus body velocity. Still-air drag is already part of every body's
## own damping, so wind adds only the difference: drag(u - v) - drag(-v).
## That is what makes size matter: the force grows with the frontal area
## (~ size^2) while the mass grows with the volume (~ size^3), and a body
## standing on the ground only moves once the force beats its grip.

const AIR_DENSITY := 1.2   # kg/m^3


## A jet for ElementWorld.add_air_jet(). `exclude` = RIDs of bodies it must
## not push (its caster); `tag` = the caster's heat tag. `knocks_down`: a
## body it blows off its feet is knocked down; `shield_blocks`: a water
## shield stops it (air goes through a sheet of falling water, so by default
## it doesn't). Walls and props always stop it.
static func jet(origin: Vector3, dir: Vector3, speed: float, core: float, spread_deg: float, reach: float,
		front: float, nozzle := 0.3, exclude: Array[RID] = [], tag := 0, knocks_down := true,
		shield_blocks := false) -> Dictionary:
	return {
		"origin": origin, "dir": dir.normalized(), "speed": speed, "core": maxf(core, 0.05),
		"spread": tan(deg_to_rad(spread_deg)), "reach": reach, "front": minf(front, reach),
		"nozzle": nozzle, "exclude": exclude, "tag": tag, "knocks_down": knocks_down,
		"shield_blocks": shield_blocks,
	}


## Air velocity (m/s) of jet `j` at `pos`.
static func jet_velocity(j: Dictionary, pos: Vector3) -> Vector3:
	var dir: Vector3 = j.dir
	var d := pos - (j.origin as Vector3)
	var x := d.dot(dir)
	var front: float = j.front
	if x <= 0.0 or x > front + 0.5:
		return Vector3.ZERO
	var b: float = j.nozzle + x * j.spread
	var r2 := (d - dir * x).length_squared()
	var u: float = j.speed * minf(1.0, j.core / x) * exp(-r2 / (b * b))
	var reach: float = j.reach
	u *= 1.0 - smoothstep(reach * 0.7, reach, x)
	u *= 1.0 - smoothstep(front - 0.5, front + 0.5, x)
	return dir * u


## The widest the jet gets (m): radius where it still blows ~5 % of its
## centreline speed, at its far end.
static func jet_radius(j: Dictionary) -> float:
	return (j.nozzle + minf(j.front, j.reach) * j.spread) * 1.75


static func drag(w: Vector3, cd_area: float) -> Vector3:
	return 0.5 * AIR_DENSITY * cd_area * w.length() * w


## Force (N) air moving at `air` puts on a body moving at `body_vel`, beyond
## the drag it already feels in still air.
static func force(air: Vector3, body_vel: Vector3, cd_area: float) -> Vector3:
	return drag(air - body_vel, cd_area) - drag(-body_vel, cd_area)


## Cd * frontal area (m^2) of a body's collision shapes seen from `dir`
## (the direction the wind blows). Boxes Cd 1.05, cylinders / capsules 0.9
## side-on, spheres 0.47.
static func cd_area_of(body: CollisionObject3D, dir: Vector3) -> float:
	var total := 0.0
	for c in body.get_children():
		var cs := c as CollisionShape3D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		var sc := cs.global_basis.get_scale()
		var d := (cs.global_basis.orthonormalized().inverse() * dir).normalized()
		var sh := cs.shape
		if sh is SphereShape3D:
			var r: float = (sh as SphereShape3D).radius * sc.x
			total += 0.47 * PI * r * r
		elif sh is CylinderShape3D or sh is CapsuleShape3D:
			var r: float
			var h: float
			var caps := 0.0
			if sh is CylinderShape3D:
				r = (sh as CylinderShape3D).radius * sc.x
				h = (sh as CylinderShape3D).height * sc.y
			else:
				r = (sh as CapsuleShape3D).radius * sc.x
				h = maxf((sh as CapsuleShape3D).height * sc.y - 2.0 * r, 0.0)
				caps = PI * r * r
			var side := sqrt(maxf(1.0 - d.y * d.y, 0.0))
			total += 0.9 * (absf(d.y) * PI * r * r + side * 2.0 * r * h + caps)
		else:
			var s := Vector3.ONE * 0.5
			if sh is BoxShape3D:
				s = (sh as BoxShape3D).size
			else:
				s = sh.get_debug_mesh().get_aabb().size
			s *= sc
			total += 1.05 * (absf(d.x) * s.y * s.z + absf(d.y) * s.x * s.z + absf(d.z) * s.x * s.y)
	return total


## Where the wind acts on a body: the middle of its collision shapes.
static func center_of(body: CollisionObject3D) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for c in body.get_children():
		var cs := c as CollisionShape3D
		if cs and not cs.disabled:
			sum += cs.global_position
			n += 1
	return sum / n if n > 0 else body.global_position
