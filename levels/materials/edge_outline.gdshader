shader_type spatial;

// A flat color with a pale line along the edges of a box. Works on a BoxMesh centred on its
// origin, at any size or scale: the box's half size is read from its own corner vertices.

uniform vec3 base_color : source_color = vec3(0.5, 0.36, 0.22);
uniform vec3 line_color : source_color = vec3(0.86, 0.86, 0.88);
uniform float line_width = 0.02;
uniform float line_strength : hint_range(0.0, 1.0) = 0.7;
// Distance from the edges of a second, fainter line that frames each face. 0 draws none.
uniform float inner_inset = 0.0;
uniform float inner_strength : hint_range(0.0, 1.0) = 0.35;

varying vec3 local_position;
// Flat, so every fragment gets a corner's value, and at a corner |VERTEX| is the half size.
varying flat vec3 half_size;

void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local_position = VERTEX * scale;
	half_size = abs(VERTEX) * scale;
}

void fragment() {
	// Distance to each pair of faces. On a face one of these is 0; the next smallest is the
	// distance to the nearest edge of that face.
	vec3 d = half_size - abs(local_position);
	float to_edge = max(min(d.x, d.y), min(max(d.x, d.y), d.z));
	float pixel = fwidth(to_edge);
	float line = (1.0 - smoothstep(line_width, line_width + pixel, to_edge)) * line_strength;
	if (inner_inset > 0.0) {
		float from_inner = abs(to_edge - inner_inset);
		float inner = (1.0 - smoothstep(line_width * 0.5, line_width * 0.5 + pixel, from_inner)) * inner_strength;
		line = max(line, inner);
	}
	ALBEDO = mix(base_color, line_color, line);
	ROUGHNESS = 0.9;
}
