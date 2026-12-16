#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."
src=tool/gpu_shaders
out=assets/shaders/pdf_tile_gpu.shaderbundle

if [[ -z "${FLUTTER_ROOT:-}" ]]; then
  fvm_version=$(sed -n 's/.*"flutter": *"\([0-9.]*\)".*/\1/p' ../../.fvmrc)
  FLUTTER_ROOT="$HOME/fvm/versions/$fvm_version"
fi

host_os=$(uname -s)
host_arch=$(uname -m)
case "$host_os:$host_arch" in
  Darwin:arm64) artifact=darwin-arm64 ;;
  Darwin:*)     artifact=darwin-x64 ;;
  Linux:aarch64|Linux:arm64) artifact=linux-arm64 ;;
  Linux:*)      artifact=linux-x64 ;;
  *)            artifact=darwin-x64 ;;
esac
impellerc="$FLUTTER_ROOT/bin/cache/artifacts/engine/$artifact/impellerc"
if [[ ! -x "$impellerc" && "$host_os" == "Darwin" ]]; then
  # FVM installations can carry translated x64 engine tools on Apple Silicon.
  impellerc="$FLUTTER_ROOT/bin/cache/artifacts/engine/darwin-x64/impellerc"
fi
if [[ ! -x "$impellerc" ]]; then
  echo "impellerc not found under $FLUTTER_ROOT/bin/cache/artifacts/engine" >&2
  exit 1
fi

bundle=$(cat <<EOF
{
  "PdfTileStencilVertex":  {"type":"vertex",   "file":"$src/pdf_tile_stencil.vert"},
  "PdfTileStencilFragment":{"type":"fragment", "file":"$src/pdf_tile_stencil.frag"},
  "PdfTileSolidVertex":    {"type":"vertex",   "file":"$src/pdf_tile_solid.vert"},
  "PdfTileSolidFragment":  {"type":"fragment", "file":"$src/pdf_tile_solid.frag"},
  "PdfTileTextureVertex":  {"type":"vertex",   "file":"$src/pdf_tile_texture.vert"},
  "PdfTileTextureFragment":{"type":"fragment", "file":"$src/pdf_tile_texture.frag"},
  "PdfTileBlendFragment":  {"type":"fragment", "file":"$src/pdf_tile_blend.frag"},
  "PdfTileGlyphVertex":    {"type":"vertex",   "file":"$src/pdf_tile_glyph.vert"},
  "PdfTileGlyphFragment":  {"type":"fragment", "file":"$src/pdf_tile_glyph.frag"},
  "PdfTileStrokeVertex":   {"type":"vertex",   "file":"$src/pdf_tile_stroke.vert"},
  "PdfTileStrokeFragment": {"type":"fragment", "file":"$src/pdf_tile_stroke.frag"},
  "PdfTileSoftMaskVertex":  {"type":"vertex",   "file":"$src/pdf_tile_soft_mask.vert"},
  "PdfTileSoftMaskFragment":{"type":"fragment", "file":"$src/pdf_tile_soft_mask.frag"}
}
EOF
)

mkdir -p assets/shaders
"$impellerc" \
  --runtime-stage-metal \
  --runtime-stage-gles \
  --runtime-stage-gles3 \
  --runtime-stage-vulkan \
  --sl="$out" \
  --shader-bundle="$bundle"

echo "wrote $out"
