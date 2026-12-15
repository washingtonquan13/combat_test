// How alight one piece of the Wall of Fire is, 0..1, from its own two
// times on the wall's clock (fire_wall_ribbons.gd keeps both): it catches
// over catch_seconds from lit_at and dies over die_seconds from died_at.
// Per piece, so the wall catches from its middle out and only the columns
// that ran out die.
uniform float clock = 0.0;
uniform float catch_seconds = 0.3;
uniform float die_seconds = 1.0;

float fire_wall_presence(vec2 lit_and_died) {
	float caught = clamp((clock - lit_and_died.x) / catch_seconds, 0.0, 1.0);
	float died = clamp((clock - lit_and_died.y) / die_seconds, 0.0, 1.0);
	return caught * (1.0 - died);
}
