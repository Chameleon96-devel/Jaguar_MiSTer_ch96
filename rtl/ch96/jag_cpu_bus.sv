// The two clocks are related, zero-phase PLL outputs. Keep the 68000's
// level-sensitive model on 79.77 MHz. Capture its bus as a unit at 53 MHz
// before the address decoder, TOM arbitration and cheat comparisons.
module jag_cpu_bus(
    input sys_clk, MCLK, CLK, VPA, BR, BGACK, DTACK, BERR, RESET_i, HALT_i,
    input [2:0] IPL,
    input [15:0] DATA_i,
    output RESET_pull, HALT_pull, E_CLK, strobe_z,
    output reg [15:0] DATA_o,
    output reg DATA_z, BG, FC_z, RW, RW_z, ADDRESS_z, AS, LDS, UDS,
    output reg [2:0] FC,
    output reg [22:0] ADDRESS
);
    wire [15:0] data_out;
    wire [2:0] fc;
    wire [22:0] addr;
    wire data_z, bg, fc_z, rw, rw_z, addr_z, as_n, lds_n, uds_n;
    reg phase=0;
    always @(posedge MCLK) phase <= CLK;
    m68kcpu cpu (
        .CLK(phase),.DATA_o(data_out),.DATA_z(data_z),.BG(bg),
        .FC(fc),.FC_z(fc_z),.RW(rw),.RW_z(rw_z),.ADDRESS(addr),
        .ADDRESS_z(addr_z),.AS(as_n),.LDS(lds_n),.UDS(uds_n),.*
    );
    always @(posedge sys_clk) begin
        DATA_o <= data_out;
        DATA_z <= data_z;
        BG <= bg;
        FC <= fc;
        FC_z <= fc_z;
        RW <= rw;
        RW_z <= rw_z;
        ADDRESS <= addr;
        ADDRESS_z <= addr_z;
        AS <= as_n;
        LDS <= lds_n;
        UDS <= uds_n;
    end
endmodule
