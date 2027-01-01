#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Include the actual platform strobe/ack sequencer, FIO decoder and Jaguar
# file logic without elaborating vendor IP or requiring a proprietary BIOS.
python3 - "$work" <<'PY'
from pathlib import Path
import sys
def part(source, first, after):
    s=Path(source).read_text()
    a=s.index(first)
    return s[a:s.index(after,a)]
p=Path(sys.argv[1])
p.joinpath('fio.vh').write_text(
    part('template/sys/sys_top.v','reg  io_ack;', 'end\n\n// HPS fan')+'end\n'+
    part('template/sys/hps_io.sv','localparam FIO_FILE_TX ', 'endmodule'))
p.joinpath('loader.vh').write_text(
    part('Jaguar.sv','reg [31:0] loader_addr;', 'reg vga_field')+
    part('Jaguar.sv','always @(posedge clk_sys) begin\n\told_cmc', '\n`ifdef MISTER_CHAMELEON96\nwire reset')+
    part('Jaguar.sv','wire [15:0] loader_data_bs =','`ifdef MISTER_CHAMELEON96\nassign DDRAM_BURSTCNT')+
    part('Jaguar.sv','wire [23:1] cart_ch2_addr =', 'wire        sdram_ch2_ready;')+
    part('Jaguar.sv','wire in_slot =', 'assign cart_wait_n ='))
PY
iverilog -g2012 -DMISTER_CHAMELEON96 -I"$work" -s tb_loader -o "$work/run" \
    sim/ch96/tb_loader.sv rtl/ch96/jag_memory.sv
vvp "$work/run"
