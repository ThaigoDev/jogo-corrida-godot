// Terreno do mundo aberto: mistura grama, terra vermelha (laterita) e rocha.
// Pesos vêm da cor do vértice (TerrainChunkBuilder): R = laterita, G = rocha, B = mata.
// UV = coordenadas de mundo (x, z) em metros.
// Custo controlado para GPU integrada: só a grama (camada dominante) usa a amostragem
// anti-repetição dupla; laterita e rocha fazem uma amostra cada.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/texture_tiling.gdshaderinc"

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grass_size_m = 5.0;
uniform float soil_size_m = 4.0;
uniform float rock_size_m = 8.0;
uniform vec3 grass_tint : source_color = vec3(0.92, 1.0, 0.85);
uniform vec3 forest_tint : source_color = vec3(0.62, 0.8, 0.55);
uniform vec3 soil_tint : source_color = vec3(1.0);
uniform vec3 rock_tint : source_color = vec3(0.95);
uniform float macro_variation : hint_range(0.0, 1.0) = 0.25;

void vertex() {
	// UV é planar (x, z): tangentes alinhadas aos eixos do mundo, ortogonalizadas à normal.
	TANGENT = normalize(vec3(1.0, 0.0, 0.0) - NORMAL * NORMAL.x);
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}

void fragment() {
	vec2 p = UV;
	float soil_w = smoothstep(0.15, 0.85, COLOR.r);
	float rock_w = smoothstep(0.2, 0.8, COLOR.g);
	float forest_w = COLOR.b;

	float blend = tiling_blend(p);
	vec3 grass = sample_untiled(grass_albedo, p, grass_size_m, blend).rgb;
	grass *= mix(grass_tint, forest_tint, forest_w);
	float macro = fbm2(p * 0.01);
	grass *= mix(1.0, 0.8 + 0.4 * macro, macro_variation);
	vec3 grass_n = texture(grass_normal, p / grass_size_m).rgb;

	vec3 color = grass;
	vec3 normal_map = grass_n;
	float roughness = 0.95;
	if (soil_w > 0.001) {
		vec3 soil = texture(soil_albedo, p / soil_size_m).rgb * soil_tint;
		color = mix(color, soil, soil_w);
		normal_map = mix(normal_map, texture(soil_normal, p / soil_size_m).rgb, soil_w);
		roughness = mix(roughness, 0.9, soil_w);
	}
	if (rock_w > 0.001) {
		vec3 rock = texture(rock_albedo, p / rock_size_m).rgb * rock_tint;
		color = mix(color, rock, rock_w);
		normal_map = mix(normal_map, texture(rock_normal, p / rock_size_m).rgb, rock_w);
		roughness = mix(roughness, 0.8, rock_w);
	}
	ALBEDO = color;
	NORMAL_MAP = normal_map;
	ROUGHNESS = roughness;
	SPECULAR = 0.25;
}
