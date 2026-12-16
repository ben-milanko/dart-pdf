in vec2 v_local;
in vec3 v_metrics;
in vec4 v_color;
out vec4 frag_color;

void main() {
  float half_len = v_metrics.x;
  float hw = v_metrics.y;
  float cap = v_metrics.z;
  float u = v_local.x;
  float av = abs(v_local.y);
  float max_cov = min(1.0, 2.0 * hw);

  float coverage;
  if (cap > 0.5 && cap < 1.5) {
    // Round caps on both ends: exact capsule distance.
    float du = max(abs(u) - half_len, 0.0);
    float d = length(vec2(du, av));
    coverage = clamp(0.5 + hw - d, 0.0, max_cov);
  } else if (cap > 2.5) {
    // Half-capsule for chained round-joined segments: smooth butt cutoff at
    // start (-half_len), round cap at end (+half_len).
    float du = max(u - half_len, 0.0);
    float d = length(vec2(du, av));
    float start_cov = clamp(0.5 + (u + half_len), 0.0, 1.0);
    coverage = clamp(0.5 + hw - d, 0.0, max_cov) * start_cov;
  } else {
    // Butt (cap == 0) or square (cap == 2) caps on both ends.
    float ext_len = cap >= 1.5 ? (half_len + hw) : half_len;
    float end_cov = clamp(0.5 + ext_len - abs(u), 0.0, min(1.0, 2.0 * ext_len));
    float side_cov = clamp(0.5 + hw - av, 0.0, max_cov);
    coverage = end_cov * side_cov;
  }
  frag_color = v_color * coverage;
}
