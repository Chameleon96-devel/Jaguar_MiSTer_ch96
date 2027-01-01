#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
iverilog -g2012 -DMISTER_CHAMELEON96 -s tb_tom -o "$work/run" sim/ch96/tb_tom.sv \
    rtl/ch96/jag_memory.sv rtl/Tom/{mem,arb,memwidth,rasgen,bus,cpu}.v
vvp "$work/run"

iverilog -g2012 -DMISTER_CHAMELEON96 -s tb_blitter -o "$work/blitter" \
    sim/ch96/tb_blitter.sv rtl/Tom/{acontrol,dcontrol}.v
vvp "$work/blitter"
