module guitar_effects (
    input wire clk, reset, frame_start,
    input wire distortion, reverb, echo,
    input wire signed [15:0] sample,
    output wire signed [15:0] output_pcm
);
    function signed [15:0] saturate(input signed [18:0] value);
        begin
            saturate = value > 19'sd32767 ? 16'sh7fff :
                       value < -19'sd32768 ? 16'sh8000 : value[15:0];
        end
    endfunction

    // Drive into a symmetric clipper with enough headroom for the wet mix.
    wire signed [18:0] driven = {{3{sample[15]}}, sample} <<< 3;
    wire signed [15:0] clipped = driven > 19'sd9000 ? 16'sd9000 :
                                 driven < -19'sd9000 ? -16'sd9000 : driven[15:0];
    wire signed [15:0] dry = distortion ? clipped : sample;

    // Three different feedback times spread a pluck into a short decay.
    wire signed [15:0] room_a, room_b, room_c;
    wire signed [15:0] send_a = saturate((dry >>> 1) + (room_a >>> 1));
    wire signed [15:0] send_b = saturate((dry >>> 1) + (room_b >>> 1));
    wire signed [15:0] send_c = saturate((dry >>> 1) + (room_c >>> 1));
    effect_delay #(.FRAMES(811)) comb_a (clk, reset, frame_start, send_a, room_a);
    effect_delay #(.FRAMES(1423)) comb_b (clk, reset, frame_start, send_b, room_b);
    effect_delay #(.FRAMES(2111)) comb_c (clk, reset, frame_start, send_c, room_c);
    wire signed [15:0] with_room = saturate(
        dry + (room_a >>> 2) + (room_b >>> 2) + (room_c >>> 2)
    );
    wire signed [15:0] room_mix = reverb ? with_room : dry;

    // One distinct repeat at 8192 / 48000 = 170.67 ms.
    wire signed [15:0] repeat_pcm;
    effect_delay #(.FRAMES(8192)) echo_line (clk, reset, frame_start, room_mix, repeat_pcm);
    assign output_pcm = echo ? saturate(room_mix + (repeat_pcm >>> 1)) : room_mix;
endmodule

module effect_delay #(parameter FRAMES = 8192) (
    input wire clk, reset, frame_start,
    input wire signed [15:0] sample,
    output wire signed [15:0] delayed
);
    localparam ADDRESS_BITS = $clog2(FRAMES);
    localparam [ADDRESS_BITS-1:0] LAST = FRAMES - 1;
    reg signed [15:0] memory [0:FRAMES-1];
    reg [ADDRESS_BITS-1:0] address;
    reg signed [15:0] stored;
    reg filled;

    // Prefetch between audio frames. A full trip through the ring warms up
    // the buffer after reset, so the RAM itself needs no reset circuitry.
    always @(posedge clk) begin
        stored <= memory[address];
        if (frame_start && !reset)
            memory[address] <= sample;
    end

    always @(posedge clk) begin
        if (reset) begin
            address <= 0;
            filled <= 0;
        end else if (frame_start) begin
            if (address == LAST) begin
                address <= 0;
                filled <= 1;
            end else begin
                address <= address + 1'b1;
            end
        end
    end

    assign delayed = filled ? stored : 16'sd0;
endmodule
