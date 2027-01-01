// Fixed 125 MHz QPI clock independent of the Jaguar clocks.
// VCO = 50 MHz x 20. C0 and C1 divide by 8. C1 starts 1.25 ns late.
module ch96_psram_pll (
    input refclk, phase_en, updn,
    input [4:0] cntsel,
    output clk, clk_cap, locked, phase_done
);
    altera_pll #(
        .fractional_vco_multiplier("false"), .reference_clock_frequency("50.0 MHz"),
        .operation_mode("direct"), .number_of_clocks(2),
        .output_clock_frequency0("125 MHz"), .phase_shift0("0 ps"), .duty_cycle0(50),
        .output_clock_frequency1("125 MHz"), .phase_shift1("1250 ps"), .duty_cycle1(50),
        .pll_type("Cyclone V"), .pll_subtype("DPS"),
        .m_cnt_hi_div(10), .m_cnt_lo_div(10),
        .n_cnt_hi_div(256), .n_cnt_lo_div(256), .n_cnt_bypass_en("true"),
        .c_cnt_hi_div0(4), .c_cnt_lo_div0(4),
        .c_cnt_hi_div1(4), .c_cnt_lo_div1(4),
        .c_cnt_prst1(2), .c_cnt_ph_mux_prst1(2),
        .pll_vco_div(1), .pll_cp_current(30), .pll_bwctrl(2000),
        .pll_output_clk_frequency("1000.000000 MHz"), .pll_fractional_division("0"),
        .mimic_fbclk_type("gclk"), .pll_fbclk_mux_2("m_cnt"), .pll_slf_rst("true")
    ) altera_pll_i (
        .rst(1'b0), .refclk(refclk), .outclk({clk_cap,clk}), .locked(locked),
        .scanclk(refclk), .cntsel(cntsel), .phase_en(phase_en), .updn(updn),
        .phase_done(phase_done), .fboutclk(), .fbclk(1'b0)
    );
endmodule

// One outstanding transfer across the clock boundary. A line consists
// of four big-endian words. A dirty eviction uses two 32-bit writes.
module jag_psram (
    input clk, scanclk, clk_cap, pll_locked, phase_done,
    output phase_en, updn, calibrated,
    output [4:0] cntsel,
    input req, write, line_write,
    input [23:1] addr,
    input [1:0] be,
    input [63:0] wdata,
    output reg ack = 0,
    output reg [63:0] reply,
    output PSRAM_CE_N, PSRAM2_CE_N,
    output [3:0] PSRAM_SIO_OUT, PSRAM_SIO_OE, PSRAM2_SIO_OUT, PSRAM2_SIO_OE,
    input [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN
);
    // Calibration is independent of CPU, OSD and download resets. Retry
    // cold/warm chip initialization if the two eyes do not overlap.
    wire cal_done, cal_fail;
    reg [3:0] power = 0;
    always @(posedge clk or negedge pll_locked)
        if (!pll_locked) power <= 0;
        else if (cal_done && cal_fail) power <= 0;
        else power <= {power[2:0],1'b1};
    wire phy_reset_n = power[3];
    assign calibrated = phy_reset_n && cal_done && !cal_fail;

    wire ready1, ready2, crd1, crd2, cwe1, cwe2;
    wire [15:0] dout1, dout2, cdin;
    wire [22:0] caddr;
    wire [1:0] cwtbt;
    wire [2:0] cap_c;
    wire step_req, step_up, step_done, step_err;
    reg clk_det;
    always @(posedge clk_cap) clk_det <= clk;

    // Calibrate before granting either chip to Jaguar memory.
    psram_cal3 #(.BASE_ADDR(23'h600000), .S(32)) cal (
        .clk(clk), .rst_n(phy_reset_n), .recal(1'b0),
        .ready1(ready1), .dout1(dout1), .rd1(crd1), .we1(cwe1),
        .ready2(ready2), .dout2(dout2), .rd2(crd2), .we2(cwe2),
        .addr(caddr), .wtbt(cwtbt), .din(cdin), .cap_c(cap_c),
        .dps_req_tgl(step_req), .dps_req_up(step_up),
        .dps_done_tgl(step_done), .dps_err(step_err),
        .clk_det(clk_det), .done(cal_done), .fail(cal_fail)
    );
    psram_dps #(.CNTSEL(5'd1)) dps (
        .scanclk(scanclk), .rst_n(phy_reset_n),
        .req_tgl(step_req), .req_up(step_up), .done_tgl(step_done),
        .err(step_err), .phase_en(phase_en), .updn(updn),
        .cntsel(cntsel), .phase_done(phase_done)
    );

    reg [1:0] req_sync = 0;
    reg active = 0, second = 0;
    wire ready, qvalid;
    wire [15:0] q;
    wire [1:0] qidx;
    wire launch = calibrated && !active && ready && (req_sync[1] != ack);
    always @(posedge clk) begin
        if (!calibrated) begin
            req_sync <= 0;
            ack <= 0;
            active <= 0;
            second <= 0;
        end else begin
            req_sync <= {req_sync[0],req};
            if (launch) active <= 1;
            if (qvalid) reply[16*(3-qidx) +: 16] <= q;
            if (active && ready) begin
                active <= 0;
                if (line_write && !second) second <= 1;
                else begin
                    second <= 0;
                    ack <= req_sync[1];
                end
            end
        end
    end

    psram_pair pair (
        .clk(clk), .clk_cap(clk_cap), .init(!phy_reset_n), .cap_sel(cap_c),
        .rd(launch && !write), .we(launch && write),
        .len(!write ? 2'd2 : line_write ? 2'd1 : 2'd0),
        .addr(line_write ? {addr[23:3],second,1'b0} : addr), .be(be),
        .din(second ? wdata[31:0] : wdata[63:32]),
        .ready(ready), .q(q), .qvalid(qvalid), .qidx(qidx),
        .cal_busy(!calibrated), .cal_addr(caddr), .cal_wtbt(cwtbt), .cal_din(cdin),
        .cal_rd1(crd1), .cal_rd2(crd2), .cal_we1(cwe1), .cal_we2(cwe2),
        .cal_ready1(ready1), .cal_ready2(ready2), .cal_dout1(dout1), .cal_dout2(dout2),
        .ce1_n(PSRAM_CE_N), .sio1_out(PSRAM_SIO_OUT), .sio1_oe(PSRAM_SIO_OE),
        .sio1_in(PSRAM_SIO_IN), .ce2_n(PSRAM2_CE_N), .sio2_out(PSRAM2_SIO_OUT),
        .sio2_oe(PSRAM2_SIO_OE), .sio2_in(PSRAM2_SIO_IN)
    );
endmodule
