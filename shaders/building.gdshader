// Fachadas de construções procedurais (casas, igreja, galpões).
// UV = metros (u ao longo da parede, v altura); UV2.x = comprimento da parede.
// COLOR.rgb = cor da tinta da casa; COLOR.a = semente (quais janelas acendem à noite).
// Janelas e porta são desenhadas pelo shader — nenhuma textura extra.
shader_type spatial;

#include "res://shaders/include/noise.gdshaderinc"

global uniform float night_amount;

uniform sampler2D wall_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wall_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float texture_size_m = 3.0;
uniform bool windows_enabled = true;
uniform float floor_height = 3.0;
uniform float bay_width = 3.2;
uniform vec3 glass_color : source_color = vec3(0.08, 0.1, 0.12);
uniform vec3 frame_color : source_color = vec3(0.35, 0.22, 0.12);
uniform vec3 lit_color : source_color = vec3(1.0, 0.78, 0.45);
uniform float lit_fraction : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	vec3 wall = texture(wall_albedo, UV / texture_size_m).rgb * COLOR.rgb;
	vec3 color = wall;
	float roughness = 0.9;
	vec3 emission = vec3(0.0);
	NORMAL_MAP = texture(wall_normal, UV / texture_size_m).rgb;

	float wall_length = max(UV2.x, 0.01);
	if (windows_enabled && UV.x > 0.7 && UV.x < wall_length - 0.7) {
		vec2 cell_id = floor(vec2(UV.x / bay_width, UV.y / floor_height));
		vec2 cell = vec2(mod(UV.x, bay_width), mod(UV.y, floor_height));
		float is_ground = step(cell_id.y, 0.5);
		// Térreo: no meio da fachada, uma porta; nas outras baias, janelas.
		float door_bay = floor(wall_length / bay_width * 0.5);
		bool door = is_ground > 0.5 && abs(cell_id.x - door_bay) < 0.5;
		vec2 lo = door ? vec2(0.95, 0.0) : vec2(0.85, 1.0);
		vec2 hi = door ? vec2(2.25, 2.3) : vec2(2.35, 2.3);
		float inside = step(lo.x, cell.x) * step(cell.x, hi.x) * step(lo.y, cell.y) * step(cell.y, hi.y);
		float frame = step(lo.x - 0.1, cell.x) * step(cell.x, hi.x + 0.1)
			* step(max(lo.y - 0.1, 0.0), cell.y) * step(cell.y, hi.y + 0.1) - inside;
		color = mix(color, frame_color, frame);
		if (inside > 0.5) {
			color = door ? frame_color * 0.8 : glass_color;
			roughness = door ? 0.7 : 0.08;
			float lit = step(hash21(cell_id + COLOR.a * 97.0), lit_fraction);
			if (!door) {
				emission = lit_color * lit * night_amount * 0.8;
			}
		}
	}
	ALBEDO = color;
	ROUGHNESS = roughness;
	EMISSION = emission;
	SPECULAR = 0.4;
}
