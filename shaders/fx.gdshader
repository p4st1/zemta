shader_type spatial;
// Светящиеся эффекты боя: вспышки, искры, кольца, шлейфы снарядов.
// Складывается со сценой (blend_add). Яркость выше 1 даёт свечение (glow).
//   mask — маска формы (мягкая точка, кольцо, полоса); без неё — сплошной цвет;
//   COLOR — цвет вершины/частицы (для шлейфов и затухания частиц);
//   fade — прозрачность конкретного экземпляра (анимируется твином).

render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0);
uniform float energy = 2.0;
uniform sampler2D mask : source_color, hint_default_white, filter_linear, repeat_disable;
// 1 — плоскость всегда смотрит в камеру (вспышки, частицы-точки).
uniform bool billboard = false;

instance uniform float fade = 1.0;

void vertex() {
	if (billboard) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
				vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
				vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
				vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
				vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

void fragment() {
	vec4 m = texture(mask, UV);
	ALBEDO = tint.rgb * COLOR.rgb * m.rgb * energy;
	ALPHA = clamp(m.a * tint.a * COLOR.a * fade, 0.0, 1.0);
}
