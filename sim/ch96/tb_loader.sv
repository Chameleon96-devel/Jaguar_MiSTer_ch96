`timescale 1ns/1ps
module tb_loader;
    reg clk_sys=0,fp_enable=0,io_clk=0,calibrated=0;
    always #9.402 clk_sys=!clk_sys;
    localparam WIDE=1,DW=15;
    reg [15:0] io_din=0;
    wire [45:0] HPS_BUS={10'b0,fp_enable,35'b0};
    reg ioctl_download=0,ioctl_wr=0,ioctl_upload,ioctl_rd;
    reg [26:0] ioctl_addr;
    reg [15:0] ioctl_index=0,ioctl_dout,ioctl_din=0;
    reg [31:0] ioctl_file_ext;
    wire ioctl_wait; wire io_wait=ioctl_wait,vs_wait=0;
    wire [15:0] ioctl_data=ioctl_dout;
    `include "fio.vh"
    reg [127:0] status=0;
    reg [15:0] loader_save;
    reg [7:0] be_save;
    reg memtrak_bios_exists=0;
    wire cart_busy; wire cart_wrack=!cart_busy;
    wire reset=!memory_online, xresetl=!reset&&!ioctl_download;
    wire cd_media_change=0, gd_wr_go=0, gd_wr_odd=0, cart_rd_any=0;
    wire memtrack_wr=0,memtrack=0,os_rd_trig=0,memtrack_wrram=0;
    wire [22:2] gd_wr_addr=0;
    wire [2:0] cart_page_mask=7;
    wire [1:0] gd_wr_word_be=0;
    wire [15:0] gd_wr_word=0;
    wire [23:0] abus_out=0;
    wire [7:0] ch1_be=0;
    wire [63:0] dram_d=0;
    `include "loader.vh"
    wire req,write,line_write;
    wire [23:1] addr;
    wire [63:0] wdata;
    wire [1:0] be;
    reg ack=0;
    jag_memory memory(.clk(clk_sys),.calibrated(calibrated),.online(memory_online),
        .ram_req(1'b0),.cas_n(1'b1),.ras_n(1'b1),.ram_addr(18'd0),
        .ram_din(64'd0),.ram_we(8'd0),.ram_q(),.ram_rdy(),
        .cart_req(cart_request),.cart_read(cart_ch2_rnw),.cart_ext(cart_ch2_addr_ext),
        .loading(loader_en),.cart_addr(cart_ch2_addr),.pages(24'h543210),
        .cart_din(cart_ch2_din),.cart_be(cart_ch2_be),.cart_q(),
        .reply(64'b0),.DDRAM_BUSY(1'b0),.DDRAM_DOUT(64'b0),.DDRAM_DOUT_READY(1'b0),
        .DDRAM_ADDR(),.DDRAM_BE(),.DDRAM_DIN(),.DDRAM_RD(),.DDRAM_WE(),.*);
    integer writes=0,delay_count=0;
    reg [23:0] next_addr;
    reg [15:0] value;
    always @(posedge clk_sys) if(req!=ack) begin
        if(!delay_count) delay_count<=$urandom_range(13,42);
        else if(delay_count==1) begin
            if(!write || line_write || be!==3 || {addr,1'b0}!==next_addr ||
               wdata[63:48]!=={value[7:0],value[15:8]})
                $fatal(1,"bad transfer %h %h expected %h %h",{addr,1'b0},wdata[63:48],next_addr,value);
            next_addr<=next_addr+2; value<=value+1'b1;
            ack<=req;writes<=writes+1;delay_count<=0;
        end else delay_count<=delay_count-1;
    end
    task tick; @(negedge clk_sys);endtask
    task send(input [15:0] word_in);
        begin
            io_din=word_in;io_clk=1;tick;while(io_ack!==1) tick;
            io_clk=0;tick;while(io_ack!==0) tick;
        end
    endtask
    task cmd(input [15:0] code,input [15:0] val);
        begin fp_enable=1;send(code);send(val);fp_enable=0;repeat(3)tick;end
    endtask
    task file_tx(input [7:0] index,input [23:0] base,input integer count,input skip);
        integer i,prior;
        begin
            prior=writes;next_addr=base;value=16'h137a;
            cmd('h55,index);cmd('h53,1);
            fp_enable=1;send('h54);
            for(i=0;i<count;i=i+1)send(16'h137a+i);
            fp_enable=0;repeat(3)tick;cmd('h53,0);
            if(writes!=prior+(skip?0:count) || cart_busy)
                $fatal(1,"index %h: got %d writes",index,writes-prior);
        end
    endtask
    initial begin
        repeat(10)tick;
        fork
            begin repeat(200)tick;calibrated=1;end
            file_tx(0,'hfe0000,33,0);
        join
        file_tx('h40,'hf80000,7,0);
        file_tx('h80,'hfc0000,11,0);
        file_tx(2,'hfe0000,70,0);
        file_tx(3,'hf80000,8,0);
        file_tx(4,'hfc0000,9,0);
        file_tx(0,0,9,1);
        file_tx('h40,0,9,1);
        file_tx('h80,0,9,1);
        file_tx(1,0,2048,0);
        $display("PASS HPS FIO, %0d writes, BIOS slots, file priority and cartridge byte order",writes);
        $finish;
    end
    initial #5000000 $fatal(1,"loader timeout");
endmodule
