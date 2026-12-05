module guitar_adc (
    input wire clk,
    input wire reset,
    input wire frame_start,
    input wire sdo,
    output reg convst,
    output reg sck,
    output reg sdi,
    output reg signed [15:0] pcm
);
    // LTC2308 command for CH0 single-ended, unipolar, awake.
    localparam [5:0] COMMAND = 6'b100010;
    reg [7:0] cycle;
    reg [11:0] shifted;
    reg configured;
    reg baseline_valid;
    reg signed [24:0] baseline;

    wire [3:0] bit_index = cycle[6:3] - 4'd4;
    wire signed [24:0] code_fixed = {1'b0, shifted, 12'b0};
    wire signed [24:0] difference = code_fixed - baseline;

    always @(posedge clk) begin
        if (reset) begin
            cycle <= 8'd255;
            convst <= 0;
            sck <= 0;
            sdi <= 0;
            shifted <= 0;
            configured <= 0;
            baseline_valid <= 0;
            baseline <= 0;
            pcm <= 0;
        end else if (frame_start) begin
            convst <= 1;
            cycle <= 1;
        end else if (cycle != 8'd255) begin
            cycle <= cycle + 1'b1;
            // Wait 2.6 us before enabling the ADC's serial output.
            if (cycle == 32)
                convst <= 0;
            if (cycle >= 32 && cycle < 128) begin
                if (cycle[2:0] == 0) begin
                    sck <= 0;
                    sdi <= bit_index < 6 ? COMMAND[4'd5 - bit_index] : 1'b0;
                end
                if (cycle[2:0] == 4) begin
                    sck <= 1;
                    shifted <= {shifted[10:0], sdo};
                end
            end
            if (cycle == 128) begin
                sck <= 0;
                configured <= 1;
                // The first transfer only sets the channel for the next conversion.
                if (configured) begin
                    baseline_valid <= 1;
                    if (!baseline_valid)
                        baseline <= code_fixed;
                    else begin
                        // Remove the input bias with a roughly 7.5 Hz DC blocker.
                        baseline <= baseline + (difference >>> 10);
                        pcm <= difference >>> 10;
                    end
                end
            end
        end
    end
endmodule
