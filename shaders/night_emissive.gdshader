// Lâmpadas (postes, placas iluminadas): apagadas de dia, acesas à noite.
shader_type spatial;

global uniform float night_amount;

uniform vec3 base_color : source_color = vec3(0.85, 0.85, 0.8);
uniform vec3 light_color : source_color = vec3(1.0, 0.85, 0.55);
uniform float energy = 3.0;

void fragment() {
	ALBEDO = base_color;
	ROUGHNESS = 0.3;
	EMISSION = light_color * energy * night_amount;
}
