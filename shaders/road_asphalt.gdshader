// Asfalto com textura fotográfica (PBR) + sinalização brasileira procedural
// (bordas brancas, eixo amarelo tracejado) e trilhas de desgaste dos pneus.
// UV da malha (RoadMeshBuilder): UV.x = 0..1 através da pista, UV.y = metros ao longo.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/texture_tiling.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = true;
uniform float texture_size_m = 3.0;
uniform vec3 tint : source_color = vec3(0.85);

uniform vec3 asphalt_color : source_color = vec3(0.16, 0.16, 0.17);
uniform vec3 edge_line_color : source_color = vec3(0.92, 0.92, 0.9);
uniform vec3 center_line_color : source_color = vec3(0.95, 0.72, 0.08);
uniform float road_width = 12.0;
uniform float edge_line_offset = 0.45;
uniform float edge_line_width = 0.18;
uniform float center_line_width = 0.14;
uniform float dash_length = 4.0;
uniform float dash_gap = 7.0;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.4;
// Calçada em cada lado (ruas da cidade). 0 = sem calçada.
uniform float sidewalk_width = 0.0;
uniform vec3 sidewalk_color : source_color = vec3(0.62, 0.6, 0.56);

float line_mask(float dist, float half_width) {
	float aa = max(fwidth(dist) * 1.5, 0.001);
	return 1.0 - smoothstep(half_width - aa, half_width + aa, dist);
}

float wheel_tracks(float across) {
	float tracks = 0.0;
	for (int lane = 0; lane < 2; lane++) {
		float lane_center = road_width * (0.25 + 0.5 * float(lane));
		tracks += 1.0 - smoothstep(0.15, 0.6, abs(across - (lane_center - 0.8)));
		tracks += 1.0 - smoothstep(0.15, 0.6, abs(across - (lane_center + 0.8)));
	}
	return clamp(tracks, 0.0, 1.0);
}

void fragment() {
	float across = UV.x * road_width;
	float along = UV.y;
	vec2 p = vec2(across, along);
	float tracks = wheel_tracks(across) * wear_amount;

	vec3 color;
	float roughness;
	if (use_textures) {
		float blend = tiling_blend(p);
		color = sample_untiled(albedo_texture, p, texture_size_m, blend).rgb * tint;
		roughness = sample_untiled(roughness_texture, p, texture_size_m, blend).g;
		NORMAL_MAP = sample_untiled(normal_texture, p, texture_size_m, blend).rgb;
	} else {
		float grain = value_noise(p * 6.0);
		color = asphalt_color * (0.75 + 0.15 * grain);
		roughness = 0.82;
	}
	float patches = fbm2(p * 0.15);
	color *= (0.85 + 0.3 * patches) * (1.0 - tracks * 0.3);
	roughness = clamp(roughness - 0.15 * tracks, 0.0, 1.0);

	float edge_left = line_mask(abs(across - edge_line_offset), edge_line_width * 0.5);
	float edge_right = line_mask(abs(across - (road_width - edge_line_offset)), edge_line_width * 0.5);
	float edge = max(edge_left, edge_right);
	float dash = step(mod(along, dash_length + dash_gap), dash_length);
	float center = line_mask(abs(across - road_width * 0.5), center_line_width * 0.5) * dash;

	float paint_wear = smoothstep(0.3, 0.7, value_noise(p * 2.5)) * wear_amount;
	float paint = max(edge, center) * (1.0 - paint_wear * 0.6);
	vec3 paint_color = mix(edge_line_color, center_line_color, center);

	color = mix(color, paint_color, paint);
	roughness = mix(roughness, 0.55, paint);

	if (sidewalk_width > 0.0) {
		float from_edge = min(across, road_width - across);
		if (from_edge < sidewalk_width) {
			// Calçada de cimento com juntas a cada 1,5 m e meio-fio escuro.
			float joint = 1.0 - smoothstep(0.0, 0.04, abs(mod(along, 1.5) - 0.75) - 0.7);
			float curb = 1.0 - smoothstep(0.12, 0.2, sidewalk_width - from_edge);
			color = sidewalk_color * (0.9 + 0.2 * patches) * (1.0 - joint * 0.25);
			color = mix(color, sidewalk_color * 0.55, curb);
			roughness = 0.85;
		}
	}
	ALBEDO = color;
	ROUGHNESS = roughness;
	SPECULAR = 0.35;
}
