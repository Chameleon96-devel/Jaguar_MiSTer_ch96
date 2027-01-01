`timescale 1ns/1ps
// Exercise Butch's MMIO path, including the registered DSA commands.
// The table of contents describes one session with a ten minute lead-out.
module tb_cd;
    reg sys_clk=0,clk=0,resetl=0;
    always #9.402 sys_clk=!sys_clk;
    always @(posedge sys_clk) clk<=!clk;
    reg cd_ex=0,cart_ce_n=1,ewe0l=1,eoe0l=1;
    reg [23:0] ain=0;
    reg [31:0] din=0;
    wire [31:0] dout;
    wire doe;
    reg [9:0] toc_addr=0;
    reg [15:0] toc_data=0;
    reg toc_wr=0,toc_done=0;
    _butch dut(.cd_en(1'b1),.cd_latency_en(1'b1),.aud_sess(1'b1),
        .eoe1l(1'b1),.ewe2l(1'b1),.aud_in(64'd0),.aud_cmp(64'd0),
        .audwaitl(1'b1),.aud_cbusy(1'b0),.cdg_in(64'd0),
        .force_music_cd(1'b0),.eeprom_din(1'b1),.dohacks(1'b0),
        .cd_valid(1'b1),.cd_sector2448(1'b0),
        .doe(doe),.dout(dout),.clk(clk),.sys_clk(sys_clk),.resetl(resetl),
        .cd_ex(cd_ex),.cart_ce_n(cart_ce_n),.ewe0l(ewe0l),.eoe0l(eoe0l),
        .ain(ain),.din(din),.toc_addr(toc_addr),.toc_data(toc_data),
        .toc_wr(toc_wr),.toc_done(toc_done));
    task tick; @(negedge sys_clk); endtask
    task command(input [15:0] op);
        begin
            ain='hdfff0a;cart_ce_n=0;ewe0l=0;din=op;
            tick;
            // Deliberately change both buses before the command executes.
            cart_ce_n=1;ewe0l=1;din='hdeadbeef;ain='hff0000;
            repeat(4)tick;
            if(dut.last_ds!==op) $fatal(1,"DSA command lost %h",op);
        end
    endtask
    task response(input [15:0] want);
        begin
            ain='hdfff0a;cart_ce_n=0;eoe0l=0;tick;
            if(doe!==1 || dout[15:0]!==want) $fatal(1,"DSA response %h expected %h",dout,want);
            cart_ce_n=1;eoe0l=1;ain=0;repeat(4)tick;
        end
    endtask
    integer i;
    initial begin
        repeat(8)tick;
        resetl=1;repeat(8)tick;
        command('h5000);response('h0301);
        command('h7001);response('h7001);
        command('h70ff);response('h0429);
        cd_ex=1;
        for(i=8;i<16;i=i+1)begin
            toc_addr=i;toc_data=i==14?10:0;toc_wr=1;tick;
            toc_wr=0;repeat(4)tick;
        end
        toc_done=1;tick;toc_done=0;repeat(8)tick;
        command('h0300);
        response('h2001);response('h2101);response('h220a);response('h2300);response('h2400);
        command('h1000);command('h1100);command('h1201);
        wait(dut.seek==1);
        if(dut.seek_delay!==1595400) $fatal(1,"bad 30 ms seek timer %d",dut.seek_delay);
        $display("PASS Butch DSA, status, DAC errors, TOC and seek timer");
        $finish;
    end
    initial #100000 $fatal(1,"timed out waiting for seek");
endmodule
