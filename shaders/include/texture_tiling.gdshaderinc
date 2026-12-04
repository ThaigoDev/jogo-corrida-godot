// Amostragem de texturas fotográficas sem padrão de repetição visível.
// Combina duas amostras (escala base e escala maior, girada) com uma máscara de ruído.
// Requer noise.gdshaderinc incluído antes.

vec2 rotate_uv(vec2 uv, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(c * uv.x - s * uv.y, s * uv.x + c * uv.y);
}

// Retorna o fator de mistura entre as duas camadas (0 = base, 1 = secundária).
float tiling_blend(vec2 world_xz) {
	return smoothstep(0.3, 0.7, value_noise(world_xz * 0.05));
}

vec4 sample_untiled(sampler2D tex, vec2 world_xz, float size_m, float blend) {
	vec4 a = texture(tex, world_xz / size_m);
	vec4 b = texture(tex, rotate_uv(world_xz, 0.9) / (size_m * 2.3) + vec2(0.37, 0.71));
	return mix(a, b, blend);
}
