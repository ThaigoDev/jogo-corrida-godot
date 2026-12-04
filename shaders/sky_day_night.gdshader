// Céu com ciclo dia/noite.
// - Dia: céu fotografado (HDRI) — nuvens reais. O sol "pintado" na foto é atenuado
//   (clamp), e o sol de verdade é desenhado na direção da luz direcional.
// - Pôr/nascer do sol: tom alaranjado perto do horizonte, do lado do sol.
// - Noite: degradê azul-escuro, estrelas e lua (oposta ao sol).
// Os uniforms são atualizados pelo DayNightCycle.
shader_type sky;
render_mode use_quarter_res_pass;

uniform sampler2D day_sky : filter_linear, repeat_enable;
uniform float day_amount : hint_range(0.0, 1.0) = 1.0;
uniform float sunset_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 sunset_color : source_color = vec3(1.0, 0.45, 0.18);
uniform vec3 night_zenith : source_color = vec3(0.01, 0.018, 0.045);
uniform vec3 night_horizon : source_color = vec3(0.04, 0.06, 0.1);
uniform float sky_energy = 1.0;

float star_hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec2 uv = vec2(atan(dir.x, dir.z) / TAU + 0.5, acos(clamp(dir.y, -1.0, 1.0)) / PI);
	vec3 day = min(texture(day_sky, uv).rgb, vec3(2.5)) * sky_energy;

	float horizon = 1.0 - abs(dir.y);
	float toward_sun = max(dot(normalize(vec3(dir.x, 0.0, dir.z)), normalize(vec3(sun_direction.x, 0.0, sun_direction.z) + 1e-4)), 0.0);
	vec3 tint = mix(vec3(1.0), sunset_color * 1.6, sunset_amount * pow(horizon, 3.0) * (0.35 + 0.65 * toward_sun));
	day *= tint;

	vec3 night = mix(night_horizon, night_zenith, clamp(dir.y * 2.0, 0.0, 1.0));
	if (!AT_QUARTER_RES_PASS && dir.y > 0.0) {
		vec3 cell = floor(dir * 400.0);
		float star = step(0.9975, star_hash(cell));
		night += vec3(star) * (1.0 - day_amount) * smoothstep(0.0, 0.2, dir.y) * 1.5;
	}

	vec3 color = mix(night, day, day_amount);

	// Sol (só acima do horizonte) e lua (oposta ao sol).
	float sun_dot = dot(dir, normalize(sun_direction));
	float sun_disk = smoothstep(0.99955, 0.9998, sun_dot);
	color += vec3(1.0, 0.92, 0.8) * sun_disk * 30.0 * smoothstep(-0.05, 0.05, sun_direction.y);
	color += vec3(1.0, 0.8, 0.55) * pow(max(sun_dot, 0.0), 200.0) * 0.6 * day_amount;
	float moon_dot = dot(dir, -normalize(sun_direction));
	float moon = smoothstep(0.9993, 0.99965, moon_dot) * (1.0 - day_amount);
	color += vec3(0.85, 0.9, 1.0) * moon * 3.0;

	COLOR = color;
}
