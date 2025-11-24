/*
* Copyright (c) 2024 Konrad Beckmann
* Copyright (c) 2024 Linus Mårtensson
* SPDX-License-Identifier: Apache-2.0
*/

`default_nettype none

module tt_um_kbeckmann_room(
input  wire [7:0] ui_in,    // Dedicated inputs
output wire [7:0] uo_out,   // Dedicated outputs
input  wire [7:0] uio_in,   // IOs: Input path
output wire [7:0] uio_out,  // IOs: Output path
output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
input  wire       ena,      // always 1 when the design is powered, so you can ignore it
input  wire       clk,      // clock
input  wire       rst_n     // reset_n - low to reset
);


    // LFSR
    reg  [22:0] LFSR                = 0;
    always @(posedge clk) begin
        if (~rst_n)
        begin
            // the "seed" value (the value that eventually determines the output
            // pattern) may never be '0' otherwise the generator "locks up"
            LFSR <= 23'b11001011000000101100101;
        end
        else
        begin
            LFSR[22:1] <= LFSR[21:0];
            LFSR[0]    <= LFSR[17] ^ LFSR[22];
        end
    end


// VGA signals
wire hsync;
wire vsync;
wire [1:0] R;
wire [1:0] G;
wire [1:0] B;
wire video_active;
wire [9:0] pix_x;
wire [9:0] pix_y;

// TinyVGA PMOD
assign uo_out = {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]};

// Unused outputs assigned to 0.
assign uio_out = 0;
assign uio_oe  = 0;

// Suppress unused signals warning
wire _unused_ok = &{ena, ui_in, uio_in};

reg [11:0] counter;


hvsync_generator hvsync_gen(
    .clk(clk),
    .reset(~rst_n),
    .hsync(hsync),
    .vsync(vsync),
    .display_on(video_active),
    .hpos(pix_x),
    .vpos(pix_y)
);

// d = x * x + y * y
wire  [8:0] points_x;
wire  [8:0] points_y;

assign points_x = 320;
assign points_y = 240;

// wire [15:0] d = ((pix_x > (points_x - 192)) & (pix_x < (points_x + 192))) ?
//     ((pix_x - points_x) * (pix_x - points_x) + (pix_y - points_y) * (pix_y - points_y)) >> 7 :
//     192;

wire [10:0] dx = {1'b0, pix_x} - {1'b0, points_x};
wire [10:0] dy = {1'b0, pix_y} - {1'b0, points_y};
wire [21:0] dist_sq = dx*dx + dy*dy;
wire inside_x = (pix_x > (points_x - 9'd192)) & (pix_x < (points_x + 9'd192));
wire [15:0] d = inside_x ? dist_sq[15:0] : 16'd192;

wire [31:0] VAL;

wire top    = pix_x + pix_y < 640 & pix_y < 150 & (480 - pix_y) + pix_x > 480;
wire left   = (480 - pix_y) + pix_x < 480 & pix_x < 150 & pix_x + pix_y < 480;
wire bottom = pix_x + pix_y > 480 & pix_y > 330 & (pix_x) + (480 - pix_y) < 640;
wire right  = pix_x + pix_y > 640 & pix_x > 490 & pix_x + (480 - pix_y) > 640;

wire lamp   = pix_x * 2 + pix_y < (2*640 - 400) & pix_y < 100 & (480 - pix_y) + pix_x*2 > 880 & pix_y > 50;


localparam top_light_intensity = 180;
wire [7:0] asdf   = (pix_y - 75);
wire [7:0] top_a  = top_light_intensity - (asdf[7] ? -asdf : asdf);

wire [7:0] asdff  = (pix_x - 320) >> 2;
wire [7:0] top_b  = top_light_intensity - (asdff[7] ? -asdff : asdff);
wire [7:0] top_l  = top_a < top_b ? top_a : top_b;

localparam back_light_intensity = 180;
wire [7:0] back_a   = (pix_x - 320) >> 2;
wire [7:0] back_l   = (pix_y>>1) + (back_a[7] ? back_a : -back_a);

wire [7:0] yl = (pix_y > 400 ? pix_y - 400 : 400 - pix_y);
wire [7:0] xl = (asdff[7] ? -asdff : asdff);
wire [7:0] bottom_l = 192 - (yl<xl?xl:yl);

assign VAL[7:0]   = left   ? 100+((150 - pix_x) >> 1) : right  ?   0 : top ? (lamp ? 192 : top_l) + (pix_x + (480-pix_y) < 540?30 - (pix_x + (480-pix_y)):0) : bottom ? bottom_l + (pix_x + pix_y < 540?20 - (pix_x + pix_y):0)  : back_l + (pix_x < 200?20 - (pix_x-180):0);
assign VAL[15:8]  = left   ?                        0 : right  ? 100+((pix_x - 640 + 150) >> 1) : top ? (lamp ? 192 : top_l) + (pix_x + pix_y > 590 ? (pix_x+pix_y-590) : 0) : bottom ? bottom_l  + (pix_x + (480 - pix_y) > 590 ? (pix_x + (480 - pix_y) - 590) : 0) : back_l + (pix_x > 440?(pix_x-440):0);
assign VAL[23:16] = left   ?                        0 : right  ?   0 : top ? (lamp ? 192 : top_l) : bottom ? bottom_l : back_l;


// Checker-board dithering, temporal
wire checkR;
assign checkR = (LFSR[5:0] < VAL[5:0]);// ^ counter[0] ^ pix_x[0] ^ ~pix_y[0];
wire checkG;
assign checkG = (LFSR[5:0] < VAL[13:8]);// ^ counter[0] ^ pix_x[0] ^ ~pix_y[0];
wire checkB;
assign checkB = (LFSR[5:0] < VAL[21:16]);// ^ counter[0] ^ pix_x[0] ^ ~pix_y[0];

assign R = video_active ? (
        (VAL[7:6]) + checkR
    ) : 2'b00;
assign G = video_active ? (
        (VAL[15:14]) + checkG
    ) : 2'b00;
assign B = video_active ? (
        (VAL[23:22]) + checkB
    ) : 2'b00;

always @(posedge vsync) begin
    if (~rst_n) begin
    counter <= 0;
    end else begin
    counter <= counter + 1;
    end
end

endmodule



/*

YY.XX

00.00 00.01 00.10 00.11
01.00 01.01 01.10 01.11
10.00 10.01 10.10 10.11
11.00 11.01 11.10 11.11



00 01 02 03 04
10 11 12 13 14
20 21 22 23 24
30 31 32 33 34
40 41 42 43 44

M L
000   {00 01 }
001 - 0.5
010
011 -
100
101 -
110




*/