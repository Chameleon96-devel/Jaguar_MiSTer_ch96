`timescale 1ns/1ps
// Same host/clock topology as Jaguar.sv. Model the pad delays separately
// from the adjustable capture clock. The second chip starts in QPI mode.
module chip #(parameter integer WARM=0, RETRY=0, DUMMY=5, parameter real BACK=0.4)
    (input sclk, ce, input [3:0] data, oe, output [3:0] result);
    wire #0.4 cs=sclk;
    wire #2.9 en=ce;
    wire [3:0] #2.9 dd=data, drive=oe;
    tri0 [3:0] sio;
    assign sio=|drive ? dd : 4'bz;
    assign #(BACK) result=sio;
    aps6404l_model #(.START_QPI(WARM),.MISS_35(RETRY),.IDLE_NS(4'bz),
                     .WAIT_EB(DUMMY),.TACLK_NS(3.5)) mem(.sclk(cs),.ce_n(en),.sio(sio));
endmodule

module tb_memory #(parameter FULL=0, RETRY=0, DUMMY=5);
    reg clk=0, clk_ps=0, clk_cap=0, scanclk=0, pll_locked=0;
    always #9.402 clk=!clk;
    always #4 clk_ps=!clk_ps;
    always #10 scanclk=!scanclk;
    wire calibrated, phase_en, updn;
    wire [4:0] cntsel;
    real phase=1.25;
    wire phase_done=!phase_en;
    always @(posedge phase_en) begin
        if(cntsel!=1) $fatal(1,"wrong capture counter");
        phase=phase+(updn ? 0.125 : -0.125);
    end
    always @(clk_ps) clk_cap <= #(phase) clk_ps;
    wire PSRAM_CE_N, PSRAM2_CE_N;
    wire [3:0] PSRAM_SIO_IN,PSRAM_SIO_OUT,PSRAM_SIO_OE;
    wire [3:0] PSRAM2_SIO_IN,PSRAM2_SIO_OUT,PSRAM2_SIO_OE;
    chip #(.RETRY(RETRY),.DUMMY(DUMMY)) c1(clk_ps,PSRAM_CE_N,PSRAM_SIO_OUT,PSRAM_SIO_OE,PSRAM_SIO_IN);
    chip #(.WARM(1),.DUMMY(DUMMY),.BACK(1.2)) c2(clk_ps,PSRAM2_CE_N,PSRAM2_SIO_OUT,PSRAM2_SIO_OE,PSRAM2_SIO_IN);
    wire req,ack,write,line_write,online;
    wire [23:1] addr;
    wire [1:0] be;
    wire [63:0] wdata,reply;
    jag_psram phy(.clk(clk_ps),.*);
    defparam phy.cal.PASSES = FULL ? 4 : 1;
    defparam phy.cal.N_WORDS = FULL ? 16 : 4;

    reg ram_req=0,cas_n=1,ras_n=1;
    reg [17:0] ram_addr;
    reg [63:0] ram_din;
    reg [7:0] ram_we;
    wire [63:0] ram_q;
    wire ram_rdy;
    reg cart_req=0,cart_read,cart_ext,loading;
    reg [23:1] cart_addr;
    reg [23:0] pages=24'h543210;
    reg [15:0] cart_din;
    reg [1:0] cart_be;
    wire [31:0] cart_q;
    wire cart_busy;
    reg DDRAM_BUSY=0,DDRAM_DOUT_READY=0;
    reg [63:0] DDRAM_DOUT;
    wire [28:0] DDRAM_ADDR;
    wire [63:0] DDRAM_DIN;
    wire [7:0] DDRAM_BE;
    wire DDRAM_RD,DDRAM_WE;
    jag_memory dut(.*);
    integer launches=0, ddr=0, accesses=0;
    always @(posedge clk_ps) if(phy.launch) launches<=launches+1;
    task tick; @(negedge clk); endtask
    task automatic ram(input [17:0] a,input [7:0] mask,input [63:0] data);
        begin
            ram_addr=a; ram_we=mask;ram_din=data;
            ras_n=0;cas_n=0;ram_req=1; #1;
            if(ram_rdy!==0) $fatal(1,"early CAS completion");
            tick; ram_req=0;
            while(!ram_rdy) tick;
            if(!mask && ram_q!==data) $fatal(1,"RAM %x: %x expected %x",a,ram_q,data);
            repeat(3) begin tick; if(!ram_rdy) $fatal(1,"unstable completion"); end
            cas_n=1; tick; tick;
            accesses=accesses+1;
        end
    endtask
    task automatic rom(input [23:0] a,input [1:0] we,input [31:0] data,input ext,load);
        begin
            if(cart_busy) $fatal(1,"busy before request");
            cart_addr=a[23:1];cart_be=we;cart_din=data[15:0];cart_ext=ext;
            loading=load;cart_read=!we;cart_req=1;tick;cart_req=0;
            if(!cart_busy) $fatal(1,"request dropped");
            while(cart_busy) tick;
            if(!we && cart_q!==data) $fatal(1,"cart %x: %x expected %x",a,cart_q,data);
            accesses=accesses+1;
        end
    endtask

    // Avalon target: stall every command, and return a read while
    // waitrequest is asserted. Exercise all four word positions.
    reg [63:0] extline=0;
    reg [31:0] expected;
    initial forever begin
        DDRAM_BUSY=1;
        wait(DDRAM_RD || DDRAM_WE);
        repeat(5) begin
            tick;
            if({DDRAM_ADDR,3'd0}!==expected || !(DDRAM_RD ^ DDRAM_WE)) $fatal(1,"DDR command");
        end
        DDRAM_BUSY=0;
        if(DDRAM_WE) begin
            for(integer k=0;k<8;k=k+1) if(DDRAM_BE[k]) extline[8*k+:8]=DDRAM_DIN[8*k+:8];
            tick;
        end else begin
            if(DDRAM_BE!==8'hff) $fatal(1,"read mask");
            tick; DDRAM_BUSY=1;repeat(2) tick;
            DDRAM_DOUT=extline;DDRAM_DOUT_READY=1;tick;DDRAM_DOUT_READY=0;
        end
        ddr=ddr+1;
    end
    reg [63:0] val,pattern;
    integer i,j,n;
    initial begin
        #100;pll_locked=1;
        wait(online);tick;
        if(!calibrated || !c1.mem.n_qpien || !c2.mem.n_qpien || c1.mem.miss35!=RETRY)
            $fatal(1,"invalid calibration");
        $display("Calibrated in %t, phase=%f",$time,phase);
        // Dirty eviction followed by a refill, including the last phrase.
        val=64'h0123456789abcdef;
        ram('h3ffff,255,val);
        ram('h3ffff,0,val);
        if(launches!=0) $fatal(1,"unexpected PSRAM access on RAM hit");
        ram('h1fff,255,~val);
        ram('h3ffff,0,val);
        for(i=1;i<256;i=i+1) begin
            pattern={$urandom,$urandom};
            for(j=0;j<8;j=j+1) if(i[j]) val[8*j+:8]=pattern[8*j+:8];
            ram('h3ffff,i,pattern);
            ram('h3ffff,0,val);
            ram('h1fff,255,~val);
            ram('h3ffff,0,val);
        end
        // Reads and writes in overlapping logical spaces must be independent.
        pages=24'h54321f;
        rom(0,3,'h1234,0,1); rom(2,3,'h5678,0,1);
        pages=24'h543210;
        rom(0,0,'h12345678,0,0);
        n=launches;rom(0,0,'h12345678,0,0);
        if(launches!=n) $fatal(1,"cart cache miss");
        rom(2,1,'h0077,0,0);rom(0,2,'h8800,0,0);
        rom(0,0,'h88345677,0,0);
        rom('h7ffffc,3,'hdead,0,1);rom('h7ffffe,3,'hbeef,0,1);
        pages=24'h543217;
        rom('h0ffffc,0,'hdeadbeef,0,0);
        rom('hf80000,3,'h1122,1,1);
        rom('hfc0000,3,'h3344,1,1);
        rom('hfe0000,3,'h5566,1,1);
        rom('hfe0002,3,'h7788,1,1);
        rom('hf80000,0,'h11220000,1,0);rom('hfc0000,0,'h33440000,1,0);
        rom('hfe0000,0,'h55667788,1,0);
        expected='h1f7e0000;
        pages=24'hf43210;
        for(i=0;i<4;i=i+1)rom('hfe0000+2*i,3,'h1100+i,0,1);
        rom('h5e0000,0,'h11001101,0,0);rom('h5e0004,0,'h11021103,0,0);
        rom('hfe0000,0,'h55667788,1,0);
        if(ddr!=5) $fatal(1,"unexpected DDR count %d",ddr);
        expected='h1f000000;
        rom('h800000,3,'haabb,0,1);
        expected='h1f7ffff8;
        rom('hfffffe,3,'hccdd,0,1);
        pages=24'h543210;
        fork
            ram(0,8'hff,64'hcafebabec0decafe);
            rom(0,0,'h88345677,0,0);
        join
        ram(0,0,64'hcafebabec0decafe);
        ram('h3ffff,0,val);
        if(c1.mem.tsp_fails||c1.mem.thd_fails||c2.mem.tsp_fails||c2.mem.thd_fails)
            $fatal(1,"pad timing");
        $display("PASS %0d memory accesses, %0d QPI frames, %0d DDR commands",accesses,launches,ddr);
        $finish;
    end
    initial #50000000 $fatal(1,"memory timeout");
endmodule
