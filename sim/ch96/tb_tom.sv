`timescale 1ns/1ps
// Drive the real TOM memory sequencer at Jaguar's two clock enables.
// Use its actual row, column, lane and ROM strobes, with an emulated
// variable-delay PSRAM engine. The chip-level test is in tb_memory.
module tb_tom;
    reg clk=0, resetl=0;
    always #9.402 clk=!clk;
    reg phase=0;
    always @(posedge clk) phase<=phase+1'd1;
    wire xvclk=phase==0,tlw=phase==1;
    reg issue=0,is_ram=1,rd=1,fast=0,row_hit=0;
    reg [1:0] speed=0;
    wire [1:0] rasl,casl,romcsl;
    wire [2:0] oel;
    wire [7:0] wel;
    wire ack_tom,ram_rdy,waitl,mux;
    _mem tom(
        .sys_clk(clk),.clk(xvclk),.tlw(tlw),.pclk(xvclk),.resetl(resetl),
        .bbreq(2'b0),.gbreq(2'b0),.obbreq(1'b0),.sizin(2'b0),.dbrl(2'b11),
        .dreqin(1'b0),.rwin(rd),.bs(is_ram?4'b1000:4'b0010),.match(row_hit),
        .intdev(1'b0),.dram(is_ram),.fextdev(1'b0),.fintdev(1'b0),
        .fdram(is_ram),.from(!is_ram),.cpu32(1'b0),.refreq(1'b0),
        .dspd(speed),.romspd(speed),.iospd(2'b0),.a(3'b0),.mw(is_ram?2'b11:2'b10),
        .ourack(1'b0),.bglin(1'b1),.brlin(1'b1),.ihandler(1'b0),.bigend(1'b1),
        .bgain(1'b1),.abs(is_ram?2'b10:2'b00),.testen(1'b0),.waitl(waitl),
        .fastrom(fast),.m68k(1'b1),.w_in(is_ram?4'd8:4'd4),.rw_in(rd),.mreq_in(issue),
        .justify_in(1'b0),.ram_rdy(ram_rdy),.turbo(1'b0),.ack(ack_tom),
        .rasl(rasl),.casl(casl),.romcsl(romcsl),.oel(oel),.wel(wel),.mux(mux));
    wire cas_n=casl[0],ras_n=rasl[0];
    reg old_cas=1, old_ras=1, old_read=0;
    reg [17:0] target=0;
    reg [9:0] row=0,ma=0;
    always @(posedge clk) begin
        if(xvclk) ma<=mux ? target[17:8] : {2'b0,target[7:0]};
        if(old_ras && !ras_n)row<=ma;
        old_cas<=cas_n;old_ras<=ras_n;old_read<=!(&oel);
    end
    wire ram_req=old_cas && !cas_n && !ras_n;
    wire cart_req=!romcsl[1] && !(&oel) && !old_read;
    wire cart_busy;
    assign waitl=!(cart_busy || cart_req);
    wire [31:0] cart_q;
    wire [63:0] ram_q;
    reg [63:0] data;
    wire req,write,line_write,online;
    wire [23:1] addr;
    wire [63:0] wdata;
    reg ack=0;
    reg [63:0] reply;
    jag_memory memory(
        .calibrated(1'b1),.ram_addr({row,ma[7:0]}),.ram_din(data),.ram_we(~wel),
        .loading(1'b0),.cart_ext(1'b0),.cart_addr({3'b000,target,2'b0}),
        .pages(24'h543210),.cart_read(1'b1),.cart_be(2'b11),.cart_din(16'd0),
        .DDRAM_BUSY(1'b0),.DDRAM_DOUT(64'd0),.DDRAM_DOUT_READY(1'b0),
        .be(),.DDRAM_ADDR(),.DDRAM_DIN(),.DDRAM_BE(),.DDRAM_RD(),.DDRAM_WE(),.*);
    reg [63:0] backing[0:262143];
    integer delay_count=0, launches=0, cmds=0;
    always @(posedge clk) begin
        if(ram_req) begin
            if({row,ma[7:0]}!==target || wel!==(rd?8'hff:8'h00))
                $fatal(1,"bad CAS %h row=%h col=%h wel=%h",target,row,ma,wel);
            cmds<=cmds+1;
        end
        if(cart_req) cmds<=cmds+1;
        if(req!=ack) begin
            if(delay_count==0) delay_count<=$urandom_range(24,60);
            else if(delay_count==1) begin
                if(write) backing[addr[20:3]]<=wdata;
                else reply<=addr[23] ? backing[addr[20:3]] : {14'h1555,addr[20:3],32'h1};
                launches<=launches+1;
                ack<=req;delay_count<=0;
            end else delay_count<=delay_count-1;
        end
    end
    task tick; @(negedge clk);endtask
    task automatic cycle(input dram,rw,same_row,input [17:0] a,input [63:0] value);
        integer before_count;
        begin
            while(!xvclk) tick;
            before_count=cmds;
            target=a;data=value;is_ram=dram;rd=rw;row_hit=same_row;
            issue=1;tick;issue=0;
            if(ack_tom!==0) $fatal(1,"request not accepted");
            while(!ack_tom) tick;
            if(cmds!=before_count+1 || req!=ack || cart_busy)
                $fatal(1,"early or duplicate completion %d %d",cmds,before_count);
            if(dram && rw && ram_q!==value) $fatal(1,"stale RAM %h expected %h",ram_q,value);
            if(!dram && cart_q!=={14'h1555,a}) $fatal(1,"stale cart data");
            repeat(5) tick;
        end
    endtask
    integer i;
    initial begin
        wait(online);tick;resetl=1;repeat(12)tick;
        for(i=0;i<4;i=i+1)begin
            speed=i;
            cycle(1,0,0,'h12341+i,64'h1122334455667700+i);
            cycle(1,1,1,'h12341+i,64'h1122334455667700+i);
            cycle(1,0,0,'h14341+i,64'h5555aaaa12345600+i);
            cycle(1,1,0,'h12341+i,64'h1122334455667700+i);
            fast=0;cycle(0,1,0,'h121+i,0);
            fast=1;cycle(0,1,0,'h241+i,0);
            cycle(0,1,0,'h241+i,0);
        end
        $display("PASS TOM, %0d accesses, %0d physical operations, all speeds and Fast ROM",cmds,launches);
        $finish;
    end
    initial #500000 $fatal(1,"timeout, commands=%d ack=%b state=%d",cmds,ack_tom,memory.state);
endmodule
