#!/bin/sh
# Translates gore/native/gore.wgsl to Metal: writes gore/metal_shader.blood, which gore/metal.blood
# compiles at launch. Needs naga (cargo install naga-cli --version 31.0.1), or NAGA=path.
# `scripts/shaders.sh --check` fails when the committed file is stale.
set -eu
cd "$(dirname "$0")/../gore/native"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"${NAGA:-naga}" gore.wgsl "$work/gore.metal" --metal-version 2.4 >/dev/null
# naga leaves its argument slots as [[user(fake0)]] without a binding map. metal.blood binds these:
#   buffers   P 0, flying/landed 1, level_in/levels 2, level_out 3
#   textures  film_in/film_tex 0, solid/air_tex 1, film_out/solid_tex 2    sampler 0
# The buffer-size argument only serves bounds checks, which are off.
sed -E \
  -e '/_buffer_sizes( \[\[user\(fake0\)\]\])?,?$/{/^[, ]*constant _mslBufferSizes/d;}' \
  -e 's/, _buffer_sizes\)/)/g' \
  -e 's/ P \[\[user\(fake0\)\]\]/ P [[buffer(0)]]/' \
  -e 's/ (flying|landed) \[\[user\(fake0\)\]\]/ \1 [[buffer(1)]]/' \
  -e 's/ (level_in|levels) \[\[user\(fake0\)\]\]/ \1 [[buffer(2)]]/' \
  -e 's/ level_out \[\[user\(fake0\)\]\]/ level_out [[buffer(3)]]/' \
  -e 's/ (film_in|film_tex) \[\[user\(fake0\)\]\]/ \1 [[texture(0)]]/' \
  -e 's/ (solid|air_tex) \[\[user\(fake0\)\]\]/ \1 [[texture(1)]]/' \
  -e 's/ (film_out|solid_tex) \[\[user\(fake0\)\]\]/ \1 [[texture(2)]]/' \
  -e 's/ smooth_samp \[\[user\(fake0\)\]\]/ smooth_samp [[sampler(0)]]/' \
  "$work/gore.metal" | perl -0pe 's/,\n\) \{/\n) {/g' >"$work/bound.metal"
if grep -nE 'fake0|_buffer_sizes' "$work/bound.metal"; then
  echo "shaders.sh: unbound arguments remain in the Metal source" >&2
  exit 1
fi
{
  echo '//! Written by scripts/shaders.sh from native/gore.wgsl. Do not edit.'
  echo
  echo 'namespace gore'
  echo
  printf 'const METAL: str = r#"'
  cat "$work/bound.metal"
  echo '"#'
} >"$work/metal_shader.blood"
if [ "${1:-}" = --check ]; then
  cmp "$work/metal_shader.blood" ../metal_shader.blood
else
  cp "$work/metal_shader.blood" ../metal_shader.blood
fi
