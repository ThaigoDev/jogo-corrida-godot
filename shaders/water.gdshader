// Água do lago: cor de profundidade + reflexo (Fresnel) + ondulação animada por ruído.
// Barato: duas amostras de uma textura de ruído gerada pela própria Godot (NoiseTexture2D).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 deep_color : source_color = vec3(0.02, 0.12, 0.14);
uniform vec3 shallow_color : source_color = vec3(0.1, 0.3, 0.28);
uniform float wave_scale = 0.04;
uniform float wave_speed = 0.02;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_position.xz * wave_scale;
	vec3 n1 = texture(wave_normal, p + vec2(TIME * wave_speed, 0.0)).rgb;
	vec3 n2 = texture(wave_normal, p * 1.7 - vec2(0.0, TIME * wave_speed * 1.3)).rgb;
	NORMAL_MAP = normalize(n1 + n2 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep_color, shallow_color, 0.35);
	METALLIC = 0.0;
	ROUGHNESS = mix(0.08, 0.02, fresnel);
	SPECULAR = 0.6;
}
