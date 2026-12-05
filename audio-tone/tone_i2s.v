module tone_i2s #(parameter EXTERNAL_PCM = 0, parameter PULSED_TONE = 0) (
    input wire mclk,
    input wire reset,
    input wire enable_tone,
    output reg bclk,
    output reg lrclk,
    output reg sdata,
    input wire [15:0] pcm,
    output wire frame_start
);
    reg [7:0] tick;
    reg [5:0] phase;
    reg [15:0] pattern_frame;
    // At 48 kHz: 250 ms low, 250 ms quiet, 250 ms high, 250 ms quiet.
    wire high_note = PULSED_TONE && pattern_frame >= 16'd24000;
    wire tone_on = !PULSED_TONE || pattern_frame < 16'd12000 ||
                   (high_note && pattern_frame < 16'd36000);
    reg [15:0] frame_sample;

    // Both channels use the same 16-bit sample, at roughly -24 dBFS.
    function [15:0] sine;
        input [5:0] index;
        begin
            case (index)
                6'd0: sine = 16'h0000;
                6'd1: sine = 16'h010b;
                6'd2: sine = 16'h0212;
                6'd3: sine = 16'h0310;
                6'd4: sine = 16'h0400;
                6'd5: sine = 16'h04df;
                6'd6: sine = 16'h05a8;
                6'd7: sine = 16'h0659;
                6'd8: sine = 16'h06ee;
                6'd9: sine = 16'h0764;
                6'd10: sine = 16'h07ba;
                6'd11: sine = 16'h07ee;
                6'd12: sine = 16'h0800;
                6'd13: sine = 16'h07ee;
                6'd14: sine = 16'h07ba;
                6'd15: sine = 16'h0764;
                6'd16: sine = 16'h06ee;
                6'd17: sine = 16'h0659;
                6'd18: sine = 16'h05a8;
                6'd19: sine = 16'h04df;
                6'd20: sine = 16'h0400;
                6'd21: sine = 16'h0310;
                6'd22: sine = 16'h0212;
                6'd23: sine = 16'h010b;
                6'd24: sine = 16'h0000;
                6'd25: sine = 16'hfef5;
                6'd26: sine = 16'hfdee;
                6'd27: sine = 16'hfcf0;
                6'd28: sine = 16'hfc00;
                6'd29: sine = 16'hfb21;
                6'd30: sine = 16'hfa58;
                6'd31: sine = 16'hf9a7;
                6'd32: sine = 16'hf912;
                6'd33: sine = 16'hf89c;
                6'd34: sine = 16'hf846;
                6'd35: sine = 16'hf812;
                6'd36: sine = 16'hf800;
                6'd37: sine = 16'hf812;
                6'd38: sine = 16'hf846;
                6'd39: sine = 16'hf89c;
                6'd40: sine = 16'hf912;
                6'd41: sine = 16'hf9a7;
                6'd42: sine = 16'hfa58;
                6'd43: sine = 16'hfb21;
                6'd44: sine = 16'hfc00;
                6'd45: sine = 16'hfcf0;
                6'd46: sine = 16'hfdee;
                6'd47: sine = 16'hfef5;
                default: sine = 16'h0000;
            endcase
        end
    endfunction

    assign frame_start = !reset && tick == 0;

    wire [4:0] slot_bit = tick[6:2];

    always @(posedge mclk) begin
        if (reset) begin
            tick <= 0;
            phase <= 0;
            pattern_frame <= 0;
            frame_sample <= 0;
            bclk <= 0;
            lrclk <= 0;
            sdata <= 0;
        end else begin
            tick <= tick + 1'b1;
            bclk <= tick[1];

            if (tick == 0) begin
                frame_sample <= enable_tone ? (EXTERNAL_PCM ? pcm :
                                tone_on ? sine(phase) : 16'h0000) : 16'h0000;
                pattern_frame <= !enable_tone || pattern_frame == 16'd47999 ?
                                 16'd0 : pattern_frame + 1'b1;
                if (!enable_tone || !tone_on)
                    phase <= 0;
                else if (high_note)
                    phase <= phase >= 6'd46 ? 6'd0 : phase + 6'd2;
                else
                    phase <= phase == 6'd47 ? 6'd0 : phase + 1'b1;
            end

            // Change LRCLK and data on the falling edge of BCLK.
            // Standard I2S puts the MSB one bit clock after LRCLK changes.
            if (tick[1:0] == 0) begin
                lrclk <= tick[7];
                if (slot_bit >= 1 && slot_bit <= 16)
                    sdata <= frame_sample[5'd16 - slot_bit];
                else
                    sdata <= 0;
            end
        end
    end
endmodule
