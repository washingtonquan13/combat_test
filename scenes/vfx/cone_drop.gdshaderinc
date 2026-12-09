// Shared by the cone volumes (fire_breath.gdshader, frost_mist.gdshader,
// lightning_cone_volume.gdshader), so they fill what ConeShape hits: not
// a plain cone from the mouth but one that comes down to the floor. The
// volume leaves the mouth as a plain cone and is let down the origin
// line (mouth to feet) as it goes out, all the way by drop_fall meters,
// so it covers the floor in front of the caster without covering the
// caster.

// From the cone's apex to the low end of its origin line, in the
// volume's own space. Zero is a plain cone.
uniform vec3 drop_local = vec3(0.0);
// Meters out by which the volume has come down the whole line.
uniform float drop_fall = 1.2;

// p (from the apex, depth meters out along a cone cone_len long) moved
// back up the origin line to where a plain cone would have it: shape
// the plain cone at the returned point and the volume is the dropped one.
vec3 cone_undrop(vec3 p, float depth, float cone_len) {
	float gg = dot(drop_local, drop_local);
	if (gg < 1e-6) {
		return p;
	}
	float most = min(1.0 - clamp(depth / cone_len, 0.0, 1.0), max(depth, 0.0) / drop_fall);
	return p - drop_local * clamp(dot(p, drop_local) / gg, 0.0, most);
}
