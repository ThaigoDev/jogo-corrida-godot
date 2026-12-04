// Terreno com textura fotográfica (PBR) projetada em coordenadas de mundo.
// Usado para grama, terra e aterros, variando apenas os uniforms.
// Anti-repetição: duas escalas misturadas por ruído + variação de cor em macroescala.
shader_type spatial;

#include "res://shaders/include/noise.gdshaderinc"
#include "res://shaders/include/texture_tiling.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = true;
// Tamanho real (m) coberto por uma repetição da textura.
uniform float texture_size_m = 4.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec3 tint : source_color = vec3(1.0);

// Cores usadas quando não há textura (e para variação em macroescala).
uniform vec3 color_a : source_color = vec3(0.20, 0.34, 0.10);
uniform vec3 color_b : source_color = vec3(0.36, 0.44, 0.15);
uniform vec3 soil_color : source_color = vec3(0.45, 0.36, 0.22);
uniform float macro_scale = 0.012;
uniform float macro_variation : hint_range(0.0, 1.0) = 0.25;
uniform float soil_amount : hint_range(0.0, 1.0) = 0.35;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.95;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_position.xz;
	float macro = fbm2(p * macro_scale);
	float soil = smoothstep(0.55, 0.75, value_noise(p * macro_scale * 2.7 + 17.0));
	vec3 macro_color = mix(color_a, color_b, macro);
	macro_color = mix(macro_color, soil_color, soil * soil_amount);

	if (use_textures) {
		float blend = tiling_blend(p);
		vec3 albedo = sample_untiled(albedo_texture, p, texture_size_m, blend).rgb;
		// Variação de tom em grande escala quebra a uniformidade a distância.
		vec3 variation = macro_color / max(dot(macro_color, vec3(0.333)), 0.001);
		albedo *= mix(vec3(1.0), variation * 0.85, macro_variation);
		ALBEDO = albedo * tint;
		NORMAL_MAP = sample_untiled(normal_texture, p, texture_size_m, blend).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
		ROUGHNESS = sample_untiled(roughness_texture, p, texture_size_m, blend).g;
	} else {
		float detail = value_noise(p * 0.6);
		ALBEDO = macro_color * (0.85 + 0.3 * detail);
		ROUGHNESS = roughness_value;
	}
	SPECULAR = 0.25;
}
