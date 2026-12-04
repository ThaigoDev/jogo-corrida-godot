// Funções de ruído compartilhadas pelos shaders do projeto.
// As coordenadas inteiras são reduzidas com mod(289) antes do hash para manter
// precisão em float32 mesmo longe da origem do mundo.

float hash21(vec2 p) {
	p = mod(p, 289.0);
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		value += amplitude * value_noise(p);
		p = p * 2.03 + vec2(17.0, 31.0);
		amplitude *= 0.5;
	}
	return value;
}

// Versão de 2 oitavas: metade do custo, suficiente para variações suaves.
float fbm2(vec2 p) {
	return 0.6667 * value_noise(p) + 0.3333 * value_noise(p * 2.03 + vec2(17.0, 31.0));
}
