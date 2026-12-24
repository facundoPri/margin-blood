#!/bin/sh
# Blood 0.0.21 builds a dependency's C with -fno-gnu-inline-asm, and the Linux
# half of its own `ui` package names its libraries with inline assembly, so an
# app that depends on `ui` does not build there. Set BLOOD_CC to this script to
# compile without that flag. macOS does not need it.
for arg do
    shift
    [ "$arg" = -fno-gnu-inline-asm ] || set -- "$@" "$arg"
done
exec "${MARGIN_CC:-clang-19}" "$@"
