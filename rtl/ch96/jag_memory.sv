// Memory behind TOM's two independent wait inputs. The 64-bit main
// RAM bus, the loader and the cartridge bus share one PSRAM pair.
// DDR is used only for the upper half of the 16 MiB GameDrive space.
module jag_memory (
    input clk, calibrated,
    output online,
    input ram_req, cas_n, ras_n,
    input [17:0] ram_addr,
    input [63:0] ram_din,
    input [7:0] ram_we,
    output reg [63:0] ram_q,
    output ram_rdy,

    input cart_req, cart_read, cart_ext, loading,
    input [23:1] cart_addr,
    input [23:0] pages,
    input [15:0] cart_din,
    input [1:0] cart_be,
    output reg [31:0] cart_q,
    output cart_busy,

    output reg req = 0, write, line_write,
    output reg [23:1] addr,
    output reg [1:0] be,
    output reg [63:0] wdata,
    input ack,
    input [63:0] reply,

    input DDRAM_BUSY, DDRAM_DOUT_READY,
    input [63:0] DDRAM_DOUT,
    output [28:0] DDRAM_ADDR,
    output [63:0] DDRAM_DIN,
    output [7:0] DDRAM_BE,
    output DDRAM_RD, DDRAM_WE
);
    // Cold start only. Soft resets cannot discard dirty lines or
    // interrupt a physical write. Wait for the dual-chip eye scan.
    reg [1:0] cal_sync = 0, ack_sync = 0;
    reg [13:0] clear = 0;
    always @(posedge clk) begin
        cal_sync <= {cal_sync[0],calibrated};
        ack_sync <= {ack_sync[0],ack};
        if (!cal_sync[1]) clear <= 0;
        else if (!clear[13]) clear <= clear + 1'd1;
    end
    assign online = clear[13] && cal_sync[1];

    // The six 1 MiB CPU windows are paged at run time only. File offsets
    // are always linear, even if a previous game changed the mapping.
    function automatic [3:0] page(input [3:0] bank, input [23:0] map);
        case (bank)
            0: page = map[3:0];
            1: page = map[7:4];
            2: page = map[11:8];
            3: page = map[15:12];
            4: page = map[19:16];
            5: page = map[23:20];
            default: page = bank;
        endcase
    endfunction
    wire [3:0] bank = loading || cart_ext ? cart_addr[23:20] : page(cart_addr[23:20],pages);
    reg [23:1] ca;
    reg high_bank, reading, cp = 0;
    reg [15:0] cd;
    reg [1:0] cb;
    assign cart_busy = !online || cp;
    // In the small-scaler configuration RAM1 has the byte window
    // 1F000000-1F7FFFFF available. Addresses on the bus are in 64-bit units.
    assign DDRAM_ADDR = {9'h03e,ca[22:3]};
    assign DDRAM_DIN = {4{cd}};
    assign DDRAM_BE = reading ? 8'hff : ({cb,6'b0} >> {ca[2:1],1'b0});

    reg [17:0] ra;
    reg [63:0] rd;
    reg [7:0] mask;
    reg rp = 0, ram_done = 0;
    // TOM holds q3a while CAS is active. The rising edge of CAS
    // ends this handshake, including consecutive accesses in one row.
    assign ram_rdy = cas_n || ras_n || ram_done;

    // 64 KiB direct-mapped write-back cache. Keep the 64-bit Jaguar
    // phrase in bus order. Invalid lines are never written back.
    reg [70:0] ram [0:8191]; // valid, dirty, tag[4:0], data
    reg [70:0] line;
    reg [63:0] fill;
    wire hit = line[70] && line[68:64] == ra[17:13];
    wire evict = line[70] && line[69] && !hit;
    function automatic [63:0] merge_bytes(input [63:0] prev, val, input [7:0] en);
        integer i;
        for (i=0;i<8;i=i+1)
            merge_bytes[8*i+:8] = en[i] ? val[8*i+:8] : prev[8*i+:8];
    endfunction
    wire [63:0] merged = merge_bytes(hit ? line[63:0] : fill, rd, mask);

    // Independent 32 KiB ROM cache. Include the backing-store bit in
    // the tag: a high GameDrive page can have the same offset as a BIOS.
    reg [74:0] rom [0:4095];
    reg [74:0] cart_line;
    wire [9:0] cart_tag = {high_bank,ca[23:15]};
    wire cart_hit = cart_line[74:64] == {1'b1,cart_tag};

    localparam IDLE=0, RAM_LOOKUP=1, EVICT=2, FILL=3, STORE=4,
               CART_LOOKUP=5, PS_CART=6, DDR_CMD=7, DDR_DATA=8, CART_FILL=9;
    reg [3:0] state = IDLE;
    assign DDRAM_RD = state == DDR_CMD && reading;
    assign DDRAM_WE = state == DDR_CMD && !reading;

    always @(posedge clk) begin
        line <= ram[ram_req ? ram_addr[12:0] : ra[12:0]];
        cart_line <= rom[ca[14:3]];
        if (!clear[13]) begin
            ram[clear[12:0]] <= 0;
            rom[clear[11:0]] <= 0;
        end else begin
            if (state == STORE)
                ram[ra[12:0]] <= {1'b1,|mask,ra[17:13],merged};
            if (state == CART_LOOKUP && !reading) rom[ca[14:3]] <= 0;
            else if (state == CART_FILL) rom[ca[14:3]] <= {1'b1,cart_tag,fill};
        end
    end

    // There is one request slot per bus. Both may arrive on the same
    // edge. TOM cannot issue the next access until its wait is released.
    always @(posedge clk) begin
        if (!online) begin
            state <= IDLE;
            req <= 0;
            cp <= 0;
            rp <= 0;
            ram_done <= 0;
        end else begin
            if (cas_n || ras_n) ram_done <= 0;
            if (ram_req && !rp) begin
                rp <= 1;
                ra <= ram_addr;
                rd <= ram_din;
                mask <= ram_we;
            end
            if (cart_req && !cp) begin
                cp <= 1;
                reading <= cart_read;
                ca <= {bank,cart_addr[19:1]};
                high_bank <= bank[3] && !cart_ext;
                cd <= cart_din;
                cb <= cart_be;
            end
            case (state)
                IDLE: begin
                    if (rp || ram_req) state <= RAM_LOOKUP;
                    else if (cp) state <= CART_LOOKUP;
                end
                RAM_LOOKUP: begin
                    if (hit && ~|mask) begin
                        ram_q <= line[63:0];
                        ram_done <= 1;
                        rp <= 0;
                        state <= IDLE;
                    end else if (evict) begin
                        addr <= {3'b100,line[68:64],ra[12:0],2'b00};
                        wdata <= line[63:0];
                        be <= 2'b11;
                        write <= 1;
                        line_write <= 1;
                        req <= !req;
                        state <= EVICT;
                    end else if (hit || &mask) state <= STORE;
                    else begin
                        addr <= {3'b100,ra,2'b00};
                        write <= 0;
                        line_write <= 0;
                        req <= !req;
                        state <= FILL;
                    end
                end
                EVICT: if (ack_sync[1] == req) begin
                    if (&mask) state <= STORE;
                    else begin
                        addr <= {3'b100,ra,2'b00};
                        write <= 0;
                        line_write <= 0;
                        req <= !req;
                        state <= FILL;
                    end
                end
                FILL: if (ack_sync[1] == req) begin
                    fill <= reply;
                    state <= STORE;
                end
                STORE: begin
                    ram_q <= merged;
                    rp <= 0;
                    ram_done <= 1;
                    state <= IDLE;
                end
                CART_LOOKUP: begin
                    if (reading && cart_hit) begin
                        cart_q <= ca[2] ? cart_line[31:0] : cart_line[63:32];
                        cp <= 0;
                        state <= IDLE;
                    end else if (high_bank) state <= DDR_CMD;
                    else begin
                        addr <= ca;
                        write <= !reading;
                        line_write <= 0;
                        wdata <= {cd,48'b0};
                        be <= cb;
                        req <= !req;
                        state <= PS_CART;
                    end
                end
                PS_CART: if (ack_sync[1] == req) begin
                    if (reading) begin
                        fill <= reply;
                        state <= CART_FILL;
                    end else begin
                        cp <= 0;
                        state <= IDLE;
                    end
                end
                DDR_CMD: if (!DDRAM_BUSY) begin
                    if (reading) state <= DDR_DATA;
                    else begin
                        cp <= 0;
                        state <= IDLE;
                    end
                end
                DDR_DATA: if (DDRAM_DOUT_READY) begin
                    fill <= DDRAM_DOUT;
                    state <= CART_FILL;
                end
                CART_FILL: begin
                    cart_q <= ca[2] ? fill[31:0] : fill[63:32];
                    cp <= 0;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
