// Vegetação por impostor (planos cruzados com foto do modelo real).
// - Recorte por alfa (alpha scissor), sem ordenação de transparência: barato.
// - Normal forçada para cima: copa iluminada de forma uniforme de qualquer ângulo.
// - Balanço de vento proporcional à altura (topo balança, base fixa).
// - Cor por instância (MultiMesh) para variar o tom entre plantas.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.45;
uniform vec3 tint : source_color = vec3(1.0);
uniform float wind_strength = 0.06;
uniform float wind_speed = 1.1;
uniform float translucency : hint_range(0.0, 1.0) = 0.3;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float sway = (1.0 - UV.y);
	sway *= sway;
	float phase = TIME * wind_speed + origin.x * 0.05 + origin.z * 0.07;
	VERTEX.x += sin(phase) * wind_strength * sway * 4.0;
	VERTEX.z += cos(phase * 0.83) * wind_strength * sway * 2.5;
}

void fragment() {
	vec4 sample_color = texture(albedo_texture, UV);
	ALBEDO = sample_color.rgb * tint * COLOR.rgb;
	ALPHA = sample_color.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	BACKLIGHT = vec3(translucency);
}
