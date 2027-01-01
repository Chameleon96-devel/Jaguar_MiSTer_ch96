`timescale 1ns/1ps
// Original 68000 boot program on the Jaguar CPU, TOM and Jerry RTL.
// Unused CD and GameDrive peripherals have no media or block RAM.
// External memory is modeled below the real cache and wait controller.
module spram #(parameter addr_width=8, data_width=8)
    (input clock,wren,input [addr_width-1:0] address, input [data_width-1:0] data,output [data_width-1:0] q);
    assign q=0;
endmodule
module spram_sz #(parameter addr_width=8, data_width=8, numwords=0,mem_init_file="",mem_name="")
    (input clock,input [addr_width-1:0] address,output [data_width-1:0] q);
    assign q=0;
endmodule
module dpram #(parameter addr_width=8, data_width=8)
    (input clock,wren_a,wren_b,input [addr_width-1:0] address_a,address_b,
    input [data_width-1:0] data_a,data_b,output [data_width-1:0] q_a,q_b);
    assign q_a=0;
    assign q_b=0;
endmodule
module tb_boot;
    reg clk=0, cpu_mclk=0;
    always #6.268 cpu_mclk=!cpu_mclk;
    initial begin
        #6.268;
        if($test$plusargs("late")) #18.804;
        clk=1;
        forever #9.402 clk=!clk;
    end
    wire fast_rom=$test$plusargs("fast");
    wire online;
    wire [23:0] abus,pages;
    wire [22:0] cpu_addr;
    wire [15:0] cpu_bus,genie;
    wire cpu_phase;
    reg [15:0] cpu_di;
    CODES #(.ADDR_WIDTH(24),.DATA_WIDTH(16),.BIG_ENDIAN(1)) cheats(
        .clk(clk),.reset(!online),.enable(1'b1),.code(129'b0),
        .addr_in({cpu_addr,1'b0}),.data_in(cpu_bus),.data_out(genie));
    always @(posedge clk) if(cpu_phase) cpu_di<=genie;
    wire [63:0] ram_din, ram_q;
    wire [9:0] ma;
    wire [3:0] uw,lw,oe;
    wire [7:0] ram_we=~{uw[3],lw[3],uw[2],lw[2],uw[1],lw[1],uw[0],lw[0]};
    wire ras_n,cas_n,os_n,cart_n,ram_rdy,cart_busy;
    reg old_cas=1,old_ras=1,old_rd=0;
    reg [23:0] old_abus=0;
    reg [9:0] row;
    wire [31:0] cart_q;
    wire read_req=!(&oe);
    wire [31:0] cart_data={cart_q[31:8],os_rom_q}; // 8-bit cartridge
    wire ram_req=online && old_cas && !cas_n && !ras_n;
    wire cart_req=online && (!cart_n || !os_n) && read_req && (!old_rd || old_abus!=abus);
    wire [7:0] os_rom_q=cart_q[8*(3-abus[1:0])+:8];
    wire [17:0] ram_addr={row,ma[7:0]};
    wire [23:1] cart_addr=(!os_n ? 23'h7f0000 : 0) | {1'b0,abus[22:2],1'b0};
    jaguar #(.SYS_CLK_HZ(53181818)) jag(
        .cpu_mclk(cpu_mclk),.sys_clk(clk),.cold_reset(!online),.xresetl_in(online),
        .dram_a(ma),.dram_ras_n(ras_n),.dram_cas_n(cas_n),.dram_oe_n(oe),
        .dram_uw_n(uw),.dram_lw_n(lw),.dram_d(ram_din),.dram_q(ram_q),
        .dram_oe(cas_n?4'd0:~oe),.ram_rdy(ram_rdy),
        .abus_out(abus),.os_rom_ce_n(os_n),.os_rom_q(os_rom_q),
        .cart_ce_n(cart_n),.cart_q(cart_data),.addr_ch3(pages),
        .xwaitl(!(cart_busy||cart_req)),.audwaitl(1'b1),.ddreq(1'b1),
        .comlynx_rx(1'b1),.ntsc(1'b1),.gamedrive_uart_rxd(1'b1),
        .m68k_addr(cpu_addr),.m68k_clk(cpu_phase),.m68k_bus_do(cpu_bus),.m68k_di(cpu_di));
    wire req,write,line_write;
    wire [23:1] addr;
    wire [63:0] wdata;
    reg [63:0] reply;
    reg ack=0;
    jag_memory memory(
        .calibrated(1'b1),.loading(1'b0),.cart_ext(!os_n),
        .cart_read(1'b1),.cart_be(2'b11),.cart_din(16'd0),
        .DDRAM_BUSY(1'b0),.DDRAM_DOUT(64'd0),.DDRAM_DOUT_READY(1'b0),
        .be(),.DDRAM_ADDR(),.DDRAM_DIN(),.DDRAM_BE(),.DDRAM_RD(),.DDRAM_WE(),.*);
    integer delay_count=0,cycles=0;
    integer transfers=0;
    always @(posedge clk) begin
        cycles<=cycles+1;
        old_cas<=cas_n;old_ras<=ras_n;old_rd<=read_req;old_abus<=abus;
        if(old_ras && !ras_n)row<=ma;
        if(ram_req) begin
            case(transfers)
                0: if(ram_addr!='h1000 || ram_we!='hc0 || ram_din[63:48]!='h1234) $fatal(1,"initial store");
                1: if(ram_addr!='h1000 || ram_we!=0) $fatal(1,"RAM read");
                2: if(ram_addr!='h1020 || ram_we!='hc0 || ram_din[63:48]!='h1234) $fatal(1,"RAM copy");
                3: begin
                    if(ram_addr!='h1040 || ram_we!='hc0 || ram_din[63:48]!='h5ac3) $fatal(1,"cart copy");
                end
                4: if(ram_addr!='h1060 || ram_we!='hc0 || ram_din[63:48]!=0) $fatal(1,"long high");
                5: if(ram_addr!='h1060 || ram_we!='h30 || ram_din[47:32]!=4) $fatal(1,"DBRA or long low %h",ram_din);
                6: if(ram_addr!='h1060 || ram_we!='h40 || ram_din[55:48]!='h56) $fatal(1,"byte");
                7,8: if(ram_addr!='h1060 || ram_we!=0) $fatal(1,"long read");
                9: if(ram_addr!='h1080 || ram_we!='hc0 || ram_din[63:48]!='h0056) $fatal(1,"long copy high");
                10: begin
                    if(ram_addr!='h1080 || ram_we!='h30 || ram_din[47:32]!=4) $fatal(1,"long copy low");
                    $display("PASS 68000 reset, MEMCON, cartridge, DBRA and RAM lanes, Fast ROM=%b late=%0d",fast_rom,$test$plusargs("late"));
                    $finish;
                end
            endcase
            transfers<=transfers+1;
        end
        if(req!=ack) begin
            if(delay_count==0) delay_count<=19+(cycles%33);
            else if(delay_count==1)begin
                case({addr[23:3],3'b0})
                    24'hfe0000:reply<=64'h001ff000_00e00100; // SP, PC
                    // MOVE.W #mode, MEMCON1 and MOVE.W #$100c, MEMCON2
                    24'hfe0100:reply<=fast_rom ? 64'h33fc0081_00f00000 : 64'h33fc0001_00f00000;
                    24'hfe0108:reply<=64'h33fc100c_00f00002;
                    // Store $1234, read it back through D0 and store it at $8100.
                    24'hfe0110:reply<=64'h33fc1234_00008000;
                    24'hfe0118:reply<=64'h30390000_800033c0;
                    // Copy the word at cartridge address $800420 to $8200.
                    24'hfe0120:reply<=64'h00008100_30390080;
                    24'hfe0128:reply<=64'h042033c0_00008200;
                    // MOVEQ #3,D1 / MOVEQ #0,D2 / ADDQ.L #1,D2 / DBRA D1,loop
                    24'hfe0130:reply<=64'h72037400_528251c9;
                    // Store D2 as a long, replace one byte, copy via D3.
                    24'hfe0138:reply<=64'hfffc23c2_00008300;
                    24'hfe0140:reply<=64'h13fc0056_00008301;
                    24'hfe0148:reply<=64'h26390000_830023c3;
                    24'hfe0150:reply<=64'h00008400_60fe4e71;
                    24'h000420:reply<=64'h5ac30000_00000000;
                    default:reply<=0;
                endcase
                ack<=req; delay_count<=0;
            end else delay_count<=delay_count-1;
        end
        if(cycles>30000)$fatal(1,"timeout %h %b %b",cpu_addr,jag.fx68k_rst,jag.fx68k_clk);
    end
endmodule
