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
        .i2s_wired_override(1'b0),.i2s_wired_i2srxd(1'b0),
        .i2s_wired_sck(1'b0),.i2s_wired_ws(1'b0),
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
    // Independent 68000 program. Copy four phrases into GPU local RAM
    // with TOM's blitter, then read them back through the CPU bus.
    wire blit=$test$plusargs("blit");
    bit cold=$test$plusargs("cold");
    reg [15:0] code[0:255];
    integer pos=0;
    task automatic emit(input [15:0] word_in);
        code[pos]=word_in;
        pos=pos+1;
    endtask
    task automatic move_long(input [31:0] dest,value);
        emit(16'h23fc); // MOVE.L #value,dest
        emit(value[31:16]); emit(value[15:0]);
        emit(dest[31:16]); emit(dest[15:0]);
    endtask
    bit gpu_test=$test$plusargs("gpu");
    bit external_code=$test$plusargs("external");
    integer gpu_base,gpu_pos;
    task automatic gpu_pair(input [15:0] first,second);
        move_long(gpu_pos,{first,second});
        gpu_pos=gpu_pos+4;
    endtask
    task automatic gpu_copy(input [5:0] opcode,input [4:0] r);
        gpu_pair({opcode,5'd0,r},16'h0880); // load (r0),r / addq #4,r0
        gpu_pair(16'he400,16'he400);         // NOPs
        gpu_pair({6'd47,5'd4,r},16'h0884);  // store r,(r4) / addq #4,r4
        gpu_pair(16'he400,16'he400);
    endtask
    function automatic [31:0] pattern(input integer i);
        pattern=32'h11112222+i*32'h01010101;
    endfunction
    initial begin
        gpu_base=external_code ? 'h8b00 : 'hf03000;
        gpu_pos=gpu_base;
        emit(16'h33fc); emit(16'h1861); emit(16'h00f0); emit(0); // MEMCON1
        emit(16'h33fc); emit(16'h35cc); emit(16'h00f0); emit(2); // MEMCON2
        move_long('hf0210c,'h70007); // big-endian GPU I/O
        if (!cold)
            for (integer i=0;i<8;i=i+1) move_long('h8520+4*i,pattern(i));
        if (gpu_test) begin
            // Run the same GPU instructions from local RAM and external RAM.
            // MOVEI #$8520,r0 / MOVEI #$8800,r4
            gpu_pair(16'h9800,16'h8520);
            gpu_pair(16'h0000,16'h9804);
            gpu_pair(16'h8800,16'h0000);
            gpu_copy(6'd41,5'd5); // LOAD
            gpu_copy(6'd40,5'd6); // LOADW, zero extended
            gpu_copy(6'd39,5'd7); // LOADB, zero extended
            gpu_copy(6'd41,5'd8); // LOAD from second half of a phrase
            gpu_pair(16'h9803,16'h2114); // stop GPU after the stores
            gpu_pair(16'h00f0,16'h8c02);
            gpu_pair(16'hbc62,16'he400);
            move_long('hf02110,gpu_base);
            move_long('hf02114,'h11);
        end else begin
            move_long('hf02204,'h4020); // A1 and A2, 16-bit pixels in phrase mode
            move_long('hf02228,'h4020);
            move_long('hf02200,'hf03000); // A1 destination
            move_long('hf0220c,0);
            move_long('hf02224,'h8520); // A2 source
            move_long('hf02230,0);
            move_long('hf0223c,'h10010); // one row of 16 words
            move_long('hf02238,'h01800001); // copy source
            emit(16'h207c); emit(16'h00f0); emit(16'h2238); // MOVEA.L #B_CMD,A0
            emit(16'h2010); emit(16'he248); emit(16'h64fa); // poll idle bit
            for (integer i=0;i<8;i=i+1) begin
                emit(16'h23f9); // MOVE.L GPU local memory to main RAM
                emit(16'h00f0); emit(16'h3000+4*i[15:0]);
                emit(0); emit(16'h8800+4*i[15:0]);
            end
        end
        emit(16'h60fe); emit(16'h4e71);
    end
    wire [7:0] word_index={addr[8:3],2'b00};
    wire [31:0] expected=pattern(transfers/2);
    integer fills=0,source_writes=0;
    wire [31:0] gpu_expected=transfers==1 ? 32'h1212 :
                             transfers==2 ? 32'h13 : pattern(transfers);
    always @(posedge clk) begin
        cycles<=cycles+1;
        old_cas<=cas_n;old_ras<=ras_n;old_rd<=read_req;old_abus<=abus;
        if(old_ras && !ras_n)row<=ma;
        if(ram_req && gpu_test) begin
            if (ram_addr[17:1]=='h880 && |ram_we) begin
                if (ram_addr!='h1100+transfers/2 || ram_we!=(transfers[0]?8'h0f:8'hf0) ||
                    (transfers[0]?ram_din[31:0]:ram_din[63:32]) !== gpu_expected)
                    $fatal(1,"GPU store %0d: data %h mask %h expected %h",transfers,ram_din,ram_we,gpu_expected);
                if (transfers==3) begin
                    $display("PASS GPU byte, word and long loads with long stores, external code=%b late=%0d",external_code,$test$plusargs("late"));
                    $finish;
                end
                transfers<=transfers+1;
            end
        end else if(ram_req && blit) begin
            if (ram_addr[17:2]==16'h0429 && |ram_we)
                source_writes<=source_writes+1;
            if (ram_addr>='h1100 && |ram_we) begin
                if (ram_addr!='h1100+transfers/4 || ram_we!=(8'hc0>>(2*(transfers%4))) ||
                    ram_din[48-16*(transfers%4)+:16] !== (transfers[0]?expected[15:0]:expected[31:16]))
                    $fatal(1,"blitter readback word %0d: data %h mask %h",transfers,ram_din,ram_we);
                if (transfers==15) begin
                    if (fills!=4 || source_writes!=(cold ? 0 : 16))
                        $fatal(1,"source fills %d, writes %d",fills,source_writes);
                    $display("PASS RAM to GPU blit, all 16 words, cold=%b late=%0d",cold,$test$plusargs("late"));
                    $finish;
                end
                transfers<=transfers+1;
            end
        end else if(ram_req) begin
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
                if ((blit || gpu_test) && addr[23:9]==15'h7f01)
                    reply<={code[word_index],code[word_index+1],code[word_index+2],code[word_index+3]};
                else if (blit && addr[23:5]=='h40429) begin // PSRAM 808520..80853f
                    fills<=fills+1;
                    reply<=cold ? {pattern(2*addr[4:3]),pattern(2*addr[4:3]+1)} : 64'd0;
                end else case({addr[23:3],3'b0})
                    24'hfe0000:reply<=(blit || gpu_test) ? 64'h001ff000_00e00200 : 64'h001ff000_00e00100; // SP, PC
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
        if(cycles>45000)$fatal(1,"timeout %h %b %b",cpu_addr,jag.fx68k_rst,jag.fx68k_clk);
    end
endmodule
