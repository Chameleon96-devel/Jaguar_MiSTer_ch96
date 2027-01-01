#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
verilator --binary --timing --converge-limit 256 --output-split 0 -j 2 -MAKEFLAGS "VM_PARALLEL_BUILDS=0 OPT_FAST=-O0" --Mdir "$work" --top-module tb_boot \
  -Wno-fatal -Wno-PINMISSING -Wno-TIMESCALEMOD -Irtl -DMISTER_CHAMELEON96 -DFAST_CLOCK -DSIMULATION \
  rtl/{jaguar,nuked-68k/68k,jag_controller_mux,jag_team_tap,jag_keyboard,gamedrive,ps2_mouse,eeprom_93c46_x16,tda1545a}.v \
  rtl/{Tom,Jerry,jaguar_common,Butch}/*.v rtl/jag_lightgun.sv rtl/ch96/{jag_memory,jag_cpu_bus}.sv rtl/cheatcodes.sv \
  sim/ch96/tb_boot.sv > "$work/build.log" 2>&1 || { cat "$work/build.log"; exit 1; }
# The CPU reads its two microcode tables relative to the working directory.
cd rtl/nuked-68k
"$work/Vtb_boot"
"$work/Vtb_boot" +fast
"$work/Vtb_boot" +late
"$work/Vtb_boot" +late +fast
"$work/Vtb_boot" +blit
"$work/Vtb_boot" +blit +late
"$work/Vtb_boot" +blit +cold
"$work/Vtb_boot" +blit +cold +late
"$work/Vtb_boot" +gpu
"$work/Vtb_boot" +gpu +late
"$work/Vtb_boot" +gpu +external
"$work/Vtb_boot" +gpu +external +late
