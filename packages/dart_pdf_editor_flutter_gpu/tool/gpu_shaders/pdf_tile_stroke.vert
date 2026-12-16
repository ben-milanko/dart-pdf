uniform VertInfo {
  mat4 mvp;
}
vert_info;

uniform StrokeInfo {
  vec2 half_viewport;
}
stroke_info;

in vec2 p0;
in vec2 p1;
in vec2 corner;
in vec2 params;
in vec4 color;

out vec2 v_local;
out vec3 v_metrics;
out vec4 v_color;

void main() {
  vec2 seg = p1 - p0;
  float seg_len = length(seg);
  vec2 u = seg_len > 1e-12 ? (seg / seg_len) : vec2(1.0, 0.0);
  vec2 n = vec2(-u.y, u.x);

  // Recover device pixels per page point from the MVP matrix and viewport
  // dimensions so one retained vertex buffer stays sharp at every zoom and
  // page rotation.
  vec2 ndc_u = (vert_info.mvp * vec4(u, 0.0, 0.0)).xy;
  float px_per_pt = max(length(ndc_u * stroke_info.half_viewport), 1e-6);

  float hw = params.x;
  float cap_style = params.y;
  float pad_pt = 1.0 / px_per_pt;
  float quad_hw = max(hw, 0.5 * pad_pt) + pad_pt;

  float ext_start = (cap_style > 0.5 && cap_style < 2.5) ? quad_hw : pad_pt;
  float ext_end = cap_style > 0.5 ? quad_hw : pad_pt;
  float half_len = seg_len * 0.5;
  float local_u_pt =
      corner.x < 0.0 ? -(half_len + ext_start) : (half_len + ext_end);
  float local_v_pt = corner.y * quad_hw;

  vec2 mid = (p0 + p1) * 0.5;
  vec2 pos = mid + u * local_u_pt + n * local_v_pt;

  v_local = vec2(local_u_pt * px_per_pt, local_v_pt * px_per_pt);
  // Match CanvasPdfDevice.strokeWidthFor: any positive stroke narrower than
  // one device pixel floors to a crisp one-device-pixel hairline (hw_px = 0.5)
  // so thin CAD/schematic linework stays solid rather than washing out.
  v_metrics = vec3(half_len * px_per_pt, max(hw * px_per_pt, 0.5), cap_style);
  v_color = color;
  gl_Position = vert_info.mvp * vec4(pos, 0.0, 1.0);
}
