`timescale 1ns/1ps
// Exercise the two TOM control changes from MiSTer PRs #54 and #55.
module tb_blitter;
    reg sys_clk=0, clk=0;
    reg [31:0] cmd=0;
    reg [15:0] x1=0, x2=0;
    reg [2:0] size=0;
    reg dwrite=0, dzwrite=0, shade=0, tick=0;
    wire [5:0] shift;
    wire [2:0] mode;

    _acontrol addr(
        .sys_clk(sys_clk), .clk(clk), .cmdld(1'b1), .gpu_din(cmd),
        .a1_x(x1), .a2_x(x2), .a1addx(2'b00), .a2addx(2'b00),
        .a1_pixsize(size), .a2_pixsize(size), .bcompen(1'b0),
        .srcen(1'b1), .sshftld(1'b1), .srcshift(shift));
    _dcontrol data(
        .sys_clk(sys_clk), .clk(clk), .cmdld(1'b1), .gpu_din(cmd),
        .atick({tick,1'b0}), .dwrite(dwrite), .dzwrite(dzwrite),
        .srcshade(shade), .daddmode(mode));

    task cycle;
        begin
            clk=0; #1 sys_clk=1; #1 sys_clk=0;
            clk=1; #1 sys_clk=1; #1 sys_clk=0;
        end
    endtask

    integer dir, s, dx, flags;
    reg [5:0] expected;
    reg expected_mode;
    initial begin
        for (dir=0; dir<2; dir=dir+1) begin
            cmd[11]=dir[0];
            cycle();
            for (s=0; s<8; s=s+1)
                for (dx=0; dx<64; dx=dx+1) begin
                    size=s[2:0];
                    x1=dir ? 63 : 63+dx;
                    x2=dir ? 63+dx : 63;
                    cycle();
                    // Sizes 6 and 7 alias 4 and 5. In 2 bpp mode TOM
                    // selects X difference bit 1 directly for shift bit 1.
                    expected=dx << (s>=6 ? s-2 : s);
                    if (s==1) expected[1]=dx[1];
                    if (shift!==expected)
                        $fatal(1,"A2=%d size=%d dx=%d shift=%h expected=%h",dir,s,dx,shift,expected);
                end
        end
        for (flags=0; flags<256; flags=flags+1) begin
            {cmd[15:12],dwrite,dzwrite,shade,tick}=flags[7:0];
            cycle();
            // The two TOP enables qualify color addition. A Z write
            // with Gouraud Z enabled is independent of those enables.
            expected_mode=(dzwrite && cmd[13] && tick) ||
                ((cmd[15]==cmd[14]) &&
                 (!(|cmd[13:12]) || (dwrite && (shade || (cmd[12] && tick)))));
            if (mode[0]!==expected_mode)
                $fatal(1,"flags=%h daddmode[0]=%b expected=%b",flags,mode[0],expected_mode);
        end
        $display("PASS TOM blitter, 1024 source shifts and 256 adder settings");
        $finish;
    end
endmodule
