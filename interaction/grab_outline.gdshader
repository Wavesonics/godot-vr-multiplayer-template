shader_type spatial;
render_mode unshaded, cull_front, world_vertex_coords;

// An inverted hull: drawn as a mesh's material_overlay, the back faces pushed out along their
// normals show as a line of constant width around the silhouette. Faces with split normals (a box's
// corners) leave small notches in the line.

uniform vec3 color : source_color = vec3(1.0, 0.88, 0.45);
// Metres.
uniform float width = 0.004;

void vertex() {
	VERTEX += normalize(NORMAL) * width;
}

void fragment() {
	ALBEDO = color;
}
