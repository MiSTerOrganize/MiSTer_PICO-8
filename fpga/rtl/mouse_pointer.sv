// Mouse pointer for hybrid cores: a PS/2 mouse and the pad's RIGHT stick move
// one pointer. The left stick never does; it is for movement, on every core.
//
// The position is kept here because packets arrive faster than the ARM reads.
// It holds 8 fraction bits so a gentle push of the stick moves slowly.

module mouse_pointer
#(
	parameter MAX  = 127,        // largest x and y
	parameter TICK = 1666667     // clocks per stick step, about 1/60 s
)
(
	input  wire        clk,
	input  wire [24:0] ps2_mouse,      // hps_io: [24] toggles per packet
	input  wire [15:0] ps2_mouse_ext,  // [7:0] wheel
	input  wire [15:0] stick,          // joystick_r_analog: [15:8] y, [7:0] x, signed
	input  wire        click,          // pad button that acts as the left button
	output wire  [7:0] x,
	output wire  [7:0] y,
	output wire  [2:0] buttons,
	output reg   [7:0] wheel
);

localparam [16:0] MIDDLE = ((MAX + 1) / 2) << 8;
localparam signed [18:0] LAST = (MAX << 8) | 255;

reg [16:0] pos_x = MIDDLE;
reg [16:0] pos_y = MIDDLE;
initial wheel = 0;

assign x = pos_x[15:8];
assign y = pos_y[15:8];
assign buttons = {ps2_mouse[2:1], ps2_mouse[0] | click};

// Stick to speed: nothing up to 20, then the square of the rest, up to about
// 2.8 pixels a step. One axis after the other, over the clocks before a tick.
function [6:0] past(input [7:0] v);
	reg [7:0] size;
	begin
		size = v[7] ? (8'd0 - v) : v;
		past = (size > 8'd20) ? size - 8'd20 : 7'd0;
	end
endfunction

reg  [6:0] px, py;
reg [13:0] sx, sy;
reg        nx, ny;
always @(posedge clk) begin
	px <= past(stick[7:0]);
	py <= past(stick[15:8]);
	nx <= stick[7];
	ny <= stick[15];
	sx <= px * px;
	sy <= py * py;
end
wire signed [18:0] stick_x = nx ? -$signed({9'd0, sx[13:4]}) : $signed({9'd0, sx[13:4]});
wire signed [18:0] stick_y = ny ? -$signed({9'd0, sy[13:4]}) : $signed({9'd0, sy[13:4]});

// PS/2 y grows upward, the screen's downward.
wire signed [18:0] mouse_x = $signed({{2{ps2_mouse[4]}}, ps2_mouse[4], ps2_mouse[15:8], 8'd0});
wire signed [18:0] mouse_y = -$signed({{2{ps2_mouse[5]}}, ps2_mouse[5], ps2_mouse[23:16], 8'd0});

reg [20:0] count = 0;
reg        tick = 0, packet = 0, seen = 0;
reg  [1:0] state = 0;
reg signed [18:0] add_x, add_y, sum_x, sum_y;

function [16:0] clamp(input signed [18:0] v);
	clamp = (v < 0) ? 17'd0 : (v > LAST) ? LAST[16:0] : v[16:0];
endfunction

always @(posedge clk) begin
	case (state)
		0: if (packet) begin
				add_x  <= mouse_x;
				add_y  <= mouse_y;
				wheel  <= wheel + ps2_mouse_ext[7:0];
				packet <= 0;
				state  <= 1;
			end
			else if (tick) begin
				add_x <= stick_x;
				add_y <= stick_y;
				tick  <= 0;
				state <= 1;
			end
		1: begin
				sum_x <= $signed({2'b00, pos_x}) + add_x;
				sum_y <= $signed({2'b00, pos_y}) + add_y;
				state <= 2;
			end
		default: begin
				pos_x <= clamp(sum_x);
				pos_y <= clamp(sum_y);
				state <= 0;
			end
	endcase

	// Last, so one that arrives just as another is taken is not lost.
	seen <= ps2_mouse[24];
	if (seen != ps2_mouse[24]) packet <= 1;
	count <= (count == TICK - 1) ? 21'd0 : count + 21'd1;
	if (count == TICK - 1) tick <= 1;
end

endmodule
