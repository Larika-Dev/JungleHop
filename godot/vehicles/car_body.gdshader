// Player / owned car body. Same vertex layout as world/shaders/prop.gdshader (PropBuilder):
// COLOR = palette color, UV = (roughness, metallic), UV2 = (tint mask, emission).
// Tinted parts (the paint) take paint_color and the finish; damage darkens, scuffs and roughens
// the paint, dirt builds up toward the sills.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://world/shaders/noise.gdshaderinc"
#include "res://world/shaders/micro.gdshaderinc"

uniform vec3 paint_color : source_color = vec3(0.7);
uniform float paint_rough = 0.2;
uniform float paint_metal = 0.3;
uniform float clearcoat_amt = 0.8;
uniform float damage = 0.0;
uniform float dirt = 0.1;
uniform float seed = 0.5;

void fragment() {
	vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 lpos = (inverse(MODEL_MATRIX) * vec4(wpos, 1.0)).xyz;
	vec3 col = pow(COLOR.rgb, vec3(2.2));
	float rough = UV.x;
	float metal = UV.y;
	bool painted = UV2.x > 0.5;
	if (painted) {
		col = paint_color * col;
		rough = paint_rough;
		metal = paint_metal;
		CLEARCOAT = clearcoat_amt * (1.0 - damage);
		CLEARCOAT_ROUGHNESS = 0.08 + damage * 0.5;
		// damage: dark scuffs and bare-metal scratches, spread by noise in the car's own space
		float n = cm_fbm(lpos.xz * 2.7 + lpos.y * 3.3 + seed * 11.0, 3);
		float scratch = smoothstep(0.93, 0.99, cm_noise(vec2(lpos.x * 40.0 + lpos.z * 6.0, lpos.y * 8.0)));
		float dmg = smoothstep(1.0 - damage, 1.0 - damage + 0.25, n);
		col = mix(col, col * 0.35, dmg * 0.8);
		col = mix(col, vec3(0.55, 0.55, 0.56), scratch * damage);
		rough = mix(rough, 0.8, dmg);
	}
	float low = 1.0 - smoothstep(0.1, 0.55, lpos.y);
	col = mix(col, col * vec3(0.5, 0.45, 0.38), low * dirt);
	// millimetre layer in the car's own space (it moves): orange peel in the paint, brushed and
	// cast metal, grained plastic and rubber trim. Glass and chrome stay smooth.
	float mamt = cm_micro_fade(length(VERTEX)) * (painted ? 1.0 : smoothstep(0.06, 0.18, rough));
	if (mamt > 0.001) {
		int mk = painted ? MICRO_PLASTIC : (metal > 0.5 ? MICRO_METAL : (rough > 0.75 ? MICRO_LEATHER : MICRO_PLASTIC));
		mat3 m3 = mat3(MODEL_MATRIX);
		vec3 ln = normalize(transpose(m3) * (mat3(INV_VIEW_MATRIX) * NORMAL));   // world -> object normal
		vec3 mn = ln;
		vec2 mc = cm_micro_apply(mk, lpos, ln, mamt, mn);
		NORMAL = normalize(mat3(VIEW_MATRIX) * (inverse(transpose(m3)) * mn));
		col *= painted ? 1.0 : mc.x;
		rough *= mc.y;
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	METALLIC = metal;
	SPECULAR = 0.5;
}
