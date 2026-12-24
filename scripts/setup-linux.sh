#!/bin/sh
# What a Debian or Ubuntu machine needs to test and build this, as root: clang 19, ui's libraries,
# a software Vulkan, and wgpu-native for the blood.
set -eu
apt-get update -qq
apt-get install -y -qq clang-19 lld-19 mesa-vulkan-drivers libwayland-dev libfreetype-dev \
  libharfbuzz-dev libfontconfig-dev libxkbcommon-dev libxcb1-dev libxcb-randr0-dev fonts-inter unzip curl
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/wgpu.zip" \
  https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.0.0/wgpu-linux-x86_64-release.zip
echo "cf614af80f23c6364a13f6569e7ae4ca7367ebf6062e3d3d6e80e205264636b4  $work/wgpu.zip" | sha256sum -c -
unzip -q "$work/wgpu.zip" -d "$work/wgpu"
mkdir -p /usr/local/include /usr/local/lib
cp -R "$work/wgpu/include/webgpu" /usr/local/include/
cp "$work/wgpu/lib/libwgpu_native.so" /usr/local/lib/
