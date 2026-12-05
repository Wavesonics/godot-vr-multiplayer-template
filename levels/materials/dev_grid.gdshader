shader_type spatial;

// A measuring grid drawn in world space, so lines stay 1 m apart on any mesh at any scale
// and line up across neighbouring floors and walls.

uniform vec3 base_color : source_color = vec3(0.5, 0.5, 0.52);
uniform vec3 line_color : source_color = vec3(0.86, 0.86, 0.88);
uniform float major_spacing = 1.0;
uniform float minor_divisions = 4.0;
uniform float major_width = 0.012;
uniform float minor_width = 0.006;
uniform float major_strength : hint_range(0.0, 1.0) = 0.55;
uniform float minor_strength : hint_range(0.0, 1.0) = 0.16;
// Length of one dash plus one gap on the minor lines. 0 draws them solid.
uniform float minor_dash = 0.125;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Coverage of the two families of lines: x for lines of constant p.x, y for lines of constant p.y.
vec2 lines(vec2 p, float spacing, float width) {
	vec2 to_line = abs(fract(p / spacing - 0.5) - 0.5) * spacing;
	vec2 pixel = fwidth(p);
	vec2 mask = 1.0 - smoothstep(vec2(width * 0.5), vec2(width * 0.5) + pixel, to_line);
	// Lines thinner than a pixel fade out instead of shimmering.
	return mask * clamp(width / max(pixel, vec2(0.00001)), 0.0, 1.0);
}

// 1 on a dash, 0 in a gap, easing to the average once dashes are smaller than a pixel.
vec2 dashes(vec2 p, float period) {
	if (period <= 0.0) {
		return vec2(1.0);
	}
	vec2 on = step(fract(p / period), vec2(0.5));
	vec2 blur = clamp(fwidth(p) / period * 2.0, 0.0, 1.0);
	return mix(on, vec2(0.5), blur);
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 p = world_position.xy;
	if (n.y > n.x && n.y > n.z) {
		p = world_position.xz;
	} else if (n.x > n.z) {
		p = world_position.zy;
	}
	vec2 major = lines(p, major_spacing, major_width);
	// Each line is dashed along its own length, which is the other axis.
	vec2 minor = lines(p, major_spacing / minor_divisions, minor_width) * dashes(p.yx, minor_dash);
	float amount = max(max(major.x, major.y) * major_strength, max(minor.x, minor.y) * minor_strength);
	ALBEDO = mix(base_color, line_color, amount);
	ROUGHNESS = 0.9;
}
