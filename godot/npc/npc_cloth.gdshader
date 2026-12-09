// Clothes and shoes (NpcWardrobe). UV.y = height / standing height,
// UV2.x = angle around the body (0.75 = front).
shader_type spatial;
render_mode cull_disabled;
#include "res://world/shaders/micro.gdshaderinc"

uniform vec3 color : source_color = vec3(0.5);
uniform vec3 color2 : source_color = vec3(0.3);
uniform int pattern = 0;     // 0 solid, 1 stripes, 2 plaid, 3 denim, 4 knit, 5 leather
uniform float is_shoe = 0.0;
uniform float detail = 1.0;
uniform int kind = 0;          // 0 top, 1 trousers, 2 skirt/dress, 3 jacket/coat, 4 shoes, 5 underwear
uniform float quilted = 0.0;   // puffer baffles
uniform float pockets = 0.0;   // jeans/chinos: front pocket openings, back pockets, belt loops

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float folds(float yn, float ang, int part) {
	// soft horizontal folds that gather at elbows, knees, the waist and hems,
	// plus long vertical drape folds on skirts
	float h = 0.0;
	float n = vnoise(vec2(ang * 40.0, yn * 30.0));
	float joint = 0.25;
	if (part == 2) joint += 1.2 * exp(-pow((yn - 0.63) / 0.03, 2.0));
	if (part == 1) joint += 1.0 * exp(-pow((yn - 0.285) / 0.03, 2.0)) + 1.2 * smoothstep(0.12, 0.05, yn);
	if (part == 0) joint += 0.8 * exp(-pow((yn - 0.585) / 0.025, 2.0));
	h += sin(yn * 380.0 + n * 9.0 + sin(ang * 25.0) * 3.0) * joint * (0.4 + 0.6 * vnoise(vec2(ang * 18.0, yn * 60.0)));
	if (part == 12) h = sin(ang * 70.0 + n * 3.0) * (0.4 + 0.6 * smoothstep(0.55, 0.3, yn)) + 0.3 * sin(yn * 300.0 + n * 5.0);
	return h * 0.5;
}

void fragment() {
	float yn = UV.y;
	if (UV2.y < 0.0) discard;   // outside the hem / neckline / cuff
	int part = int(floor(UV.x + 0.01));
	float e = 0.0015;
	float f0 = folds(yn, UV2.x, part);
	float fy = folds(yn + e, UV2.x, part);
	float fx = folds(yn, UV2.x + e, part);
	vec3 nm = normalize(vec3((f0 - fx) * 0.35 * detail, (f0 - fy) * 0.35 * detail, 1.0)) * 0.5 + 0.5;
	vec2 q = vec2(UV2.x * 520.0, yn * 1700.0);   // about 1 mm cells
	vec3 c = color;
	float rough = 0.85;
	float spec = 0.25;
	if (pattern == 1) {
		c = mix(color, color2, step(0.5, fract(yn * 70.0)));
	} else if (pattern == 2) {
		float a = step(0.62, fract(yn * 45.0));
		float b = step(0.62, fract(UV2.x * 36.0));
		c = mix(color, color2, max(a, b) * 0.75);
		c = mix(c, color2 * 0.7, a * b);
	} else if (pattern == 3) {
		// diagonal twill, faded out where it would alias into moire at a distance
		float tw = (q.x + q.y) * 0.9;
		float aa = clamp(1.0 - fwidth(tw) * 1.5, 0.0, 1.0);
		float twill = 0.5 + 0.5 * sin(tw * 6.2832);
		c *= 0.9 + 0.14 * twill * detail * aa + 0.1 * vnoise(q * vec2(0.05, 0.6));
	} else if (pattern == 4) {
		c *= 0.9 + 0.12 * abs(sin(q.x * 2.2)) * detail * (0.7 + 0.3 * sin(q.y * 1.6));
		rough = 0.95;
	} else if (pattern == 5) {
		rough = 0.45;
		spec = 0.45;
	}
	c *= 0.97 + 0.06 * vnoise(q * 0.35) * detail;
	if (is_shoe > 0.5 && yn < 0.012) { c = color2; rough = 0.7; }   // sole
	c *= 0.93 + 0.07 * f0;   // shading in the fold valleys
	// seams: a stitched line down the sides and around the hems
	float seam_d = min(abs(fract(UV2.x + 0.5) - 0.5), abs(fract(UV2.x) - 0.5));   // side seams (0.75 = front)
	float seam = 1.0 - smoothstep(0.002, 0.004, seam_d);
	float stitch = step(0.5, fract(yn * 900.0)) * (1.0 - smoothstep(0.004, 0.006, abs(seam_d - 0.006)));
	c *= 1.0 - seam * 0.15 * detail;
	c = mix(c, color2 * 1.2, stitch * 0.5 * detail * float(pattern == 3));
	// Construction details. UV2.y = distance inside the garment's edge (height
	// fractions, ~1.7 m), so hems, cuffs, collars and waistbands sit at the edges.
	float edge = UV2.y;
	float ang = UV2.x;    // 0.75 = centre front, 0.25 = centre back
	if (kind != 4 && kind != 5 && part != 12) {
		float band = (kind == 1) ? 0.022 : 0.012;          // waistband / hem band
		float in_band = 1.0 - smoothstep(band - 0.001, band, edge);
		c *= 1.0 - 0.07 * in_band;
		float st = 1.0 - smoothstep(0.0006, 0.0012, abs(edge - band + 0.002));
		c = mix(c, c * 0.72, st * step(0.5, fract(yn * 600.0)) * detail);
	}
	if (pockets > 0.5 && part <= 1) {
		float fa = abs(ang - 0.75);           // from centre front
		float ba = abs(ang - 0.25);           // from centre back
		// front pocket openings: a curve from the waistband down to the side
		float py = 0.6 - 0.022 - (fa - 0.07) * 0.55;
		float pk = (1.0 - smoothstep(0.0008, 0.0018, abs(yn - py))) * step(0.07, fa) * step(fa, 0.15);
		// back patch pockets
		float bp = step(0.025, ba) * step(ba, 0.1) * step(0.505, yn) * step(yn, 0.565);
		float bpe = bp * (1.0 - step(0.03, ba) * step(ba, 0.095) * step(0.51, yn) * step(yn, 0.56));
		// belt loops
		float loop = step(abs(fract(ang * 8.0 + 0.5) - 0.5), 0.012) * (1.0 - smoothstep(0.02, 0.022, edge));
		c = mix(c, c * 0.62, max(pk, bpe * 0.8) * detail);
		c = mix(c, c * 0.8, loop);
	}
	if (quilted > 0.5) {
		float q = abs(fract(yn * 38.0) - 0.5) * 2.0;     // horizontal baffles ~4.5 cm
		nm = normalize(vec3(0.0, (q < 0.15 ? 1.0 : -0.25) * sign(fract(yn * 38.0) - 0.5) * 0.45, 1.0)) * 0.5 + 0.5;
		c *= 0.78 + 0.22 * smoothstep(0.0, 0.35, q);
		rough = 0.6;
		spec = 0.3;
	}
	// millimetre threads: woven yarn (or pebbled leather on leather goods and shoes), mapped in
	// metres around the garment so a weave thread is ~0.8 mm wide
	float mamt = cm_micro_fade(length(VERTEX)) * detail;
	if (mamt > 0.001) {
		bool leath = pattern == 5 || kind == 4;
		float circ = (kind == 1 || kind == 4) ? 0.4 : 1.0;
		vec2 nxy = nm.xy * 2.0 - 1.0;
		vec2 mc = cm_micro_apply_uv(leath ? MICRO_LEATHER : MICRO_FABRIC, vec2(UV2.x * circ, yn * 1.72), mamt * (leath ? 0.7 : 1.0), nxy);
		nm = normalize(vec3(nxy, 1.0)) * 0.5 + 0.5;
		c *= mc.x;
		rough = clamp(rough * mc.y, 0.05, 1.0);
	}
	NORMAL_MAP = nm;
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = spec;
	if (pattern == 5) {
		CLEARCOAT = 0.4;            // leather / shoe finish
		CLEARCOAT_ROUGHNESS = 0.35;
	} else {
		RIM = pattern == 4 ? 0.5 : 0.3;   // fabric sheen at grazing angles (fuzz on knits)
		RIM_TINT = 0.75;
	}
}
