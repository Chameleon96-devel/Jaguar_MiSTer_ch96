#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Reuse the zero-filled peripheral RAM stub from the CPU test.
iverilog -g2012 -DMISTER_CHAMELEON96 -s tb_cd -o "$work/run" \
    sim/ch96/{tb_cd,tb_boot}.sv rtl/Butch/{butch,butch_i2s}.v
vvp "$work/run"
