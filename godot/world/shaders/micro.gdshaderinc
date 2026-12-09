// Millimetre micro-detail shared by the world, prop, car and NPC shaders.
// Seven baked, seamlessly tiling maps (tools/bake_micro_maps.py), each 20 cm across at 1024 px
// (~0.2 mm per texel): R,G normal x/y, B cavity (pores, grain, weave gaps), A roughness factor.
// Sampled with anisotropic mip-mapped filtering, so the detail resolves right up to the lens and
// melts into the base colour / roughness further away instead of shimmering.
global uniform sampler2D cm_micro_stone : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D cm_micro_wood : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D cm_micro_fabric : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D cm_micro_metal : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D cm_micro_plastic : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D cm_micro_leather : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D cm_micro_skin : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float cm_micro;   // distance (m) the detail reaches; 0 = off (Low preset)

const int MICRO_STONE = 0;
const int MICRO_WOOD = 1;
const int MICRO_FABRIC = 2;
const int MICRO_METAL = 3;
const int MICRO_PLASTIC = 4;
const int MICRO_LEATHER = 5;
const int MICRO_SKIN = 6;
const float MICRO_TILE = 0.2;          // metres covered by one map
const float MICRO_CAVITY_MEAN = 0.93;  // the baker normalises every map's cavity to this mean
const float MICRO_ROUGH_MEAN = 0.95;

vec4 cm_micro_tex(int kind, vec2 uv) {
	if (kind == MICRO_WOOD) return texture(cm_micro_wood, uv);
	if (kind == MICRO_FABRIC) return texture(cm_micro_fabric, uv);
	if (kind == MICRO_METAL) return texture(cm_micro_metal, uv);
	if (kind == MICRO_PLASTIC) return texture(cm_micro_plastic, uv);
	if (kind == MICRO_LEATHER) return texture(cm_micro_leather, uv);
	if (kind == MICRO_SKIN) return texture(cm_micro_skin, uv);
	return texture(cm_micro_stone, uv);
}

// World-space micro coordinates without float precision loss far from the origin: the camera
// position wrapped to a whole number of tiles plus the (precise) view-space offset.
vec3 cm_micro_pos(vec3 vtx, mat4 inv_view) {
	return mod(inv_view[3].xyz, MICRO_TILE * 4.0) + mat3(inv_view) * vtx;
}

// 0..1 weight of the micro layer at view distance d (m).
float cm_micro_fade(float d) {
	return cm_micro <= 0.0 ? 0.0 : 1.0 - smoothstep(cm_micro * 0.55, cm_micro, d);
}

// Triplanar micro detail. p = position in metres (world via cm_micro_pos, or object space for
// things that move), wn = unit normal in the same space, amt = strength (0 skips all sampling).
// Returns (cavity, roughness factor) normalised to mean 1, and the perturbed normal in nrm.
vec2 cm_micro_apply(int kind, vec3 p, vec3 wn, float amt, inout vec3 nrm) {
	if (amt <= 0.001) return vec2(1.0);
	vec3 w = pow(abs(wn), vec3(4.0));
	w /= (w.x + w.y + w.z);
	vec3 q = p / MICRO_TILE;
	vec4 tx = w.x > 0.02 ? cm_micro_tex(kind, q.zy) : vec4(0.5, 0.5, MICRO_CAVITY_MEAN, MICRO_ROUGH_MEAN);
	vec4 ty = w.y > 0.02 ? cm_micro_tex(kind, q.xz) : vec4(0.5, 0.5, MICRO_CAVITY_MEAN, MICRO_ROUGH_MEAN);
	vec4 tz = w.z > 0.02 ? cm_micro_tex(kind, q.xy) : vec4(0.5, 0.5, MICRO_CAVITY_MEAN, MICRO_ROUGH_MEAN);
	// whiteout-style blend of the three tangent-space normals onto the surface normal
	vec2 nx = (tx.xy * 2.0 - 1.0) * amt;
	vec2 ny = (ty.xy * 2.0 - 1.0) * amt;
	vec2 nz = (tz.xy * 2.0 - 1.0) * amt;
	vec3 n = nrm;
	vec3 px = vec3(n.x, n.y + nx.y, n.z + nx.x);
	vec3 py = vec3(n.x + ny.x, n.y, n.z + ny.y);
	vec3 pz = vec3(n.x + nz.x, n.y + nz.y, n.z);
	nrm = normalize(px * w.x + py * w.y + pz * w.z);
	vec4 t = tx * w.x + ty * w.y + tz * w.z;
	return vec2(mix(1.0, t.z / MICRO_CAVITY_MEAN, amt), mix(1.0, t.w / MICRO_ROUGH_MEAN, amt));
}

// Same, for surfaces mapped by their own 2D coordinates (NPC bodies and clothes): uv in metres.
vec2 cm_micro_apply_uv(int kind, vec2 uv_m, float amt, inout vec2 nxy) {
	if (amt <= 0.001) return vec2(1.0);
	vec4 t = cm_micro_tex(kind, uv_m / MICRO_TILE);
	nxy += (t.xy * 2.0 - 1.0) * amt;
	return vec2(mix(1.0, t.z / MICRO_CAVITY_MEAN, amt), mix(1.0, t.w / MICRO_ROUGH_MEAN, amt));
}
