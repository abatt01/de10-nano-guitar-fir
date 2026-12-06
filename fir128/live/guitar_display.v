module guitar_display (
    input wire clk, reset,
    input wire [17:0] avs_address,
    input wire avs_read, avs_write,
    input wire [31:0] avs_writedata,
    output reg [31:0] avs_readdata,
    input wire [3:0] sw,
    input wire key_n, adc_sdo,
    output wire adc_convst, adc_sck, adc_sdi,
    output wire dac_mclk, dac_bclk, dac_lrclk, dac_data,
    output wire hdmi_clk, hdmi_de, hdmi_hs, hdmi_vs,
    output wire [23:0] hdmi_data
);
    wire audio_clk, video_clk, audio_locked, video_locked;
    guitar_display_pll #(.M(29), .D(118)) audio_pll(clk, reset | !key_n, audio_clk, audio_locked);
    guitar_display_pll #(.M(13), .D(10)) video_pll(clk, reset, video_clk, video_locked);
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] audio_ready = 0, video_ready = 0;
    always @(posedge audio_clk or negedge audio_locked)
        if (!audio_locked) audio_ready <= 0;
        else audio_ready <= {audio_ready[0], 1'b1};
    always @(posedge video_clk or negedge video_locked)
        if (!video_locked) video_ready <= 0;
        else video_ready <= {video_ready[0], 1'b1};

    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [3:0] audio_sw_meta, audio_sw;
    always @(posedge audio_clk) begin
        audio_sw_meta <= sw;
        audio_sw <= audio_sw_meta;
    end
    wire frame_start;
    wire signed [15:0] pcm;
    wire signed [19:0] wide_pcm = {{4{pcm[15]}}, pcm};
    wire signed [19:0] amplified = wide_pcm <<< 4;
    wire signed [15:0] input_pcm = amplified > 20'sd32767 ? 16'h7fff :
                                  amplified < -20'sd32768 ? 16'h8000 : amplified[15:0];
    guitar_adc adc (.clk(audio_clk), .reset(!audio_ready[1]), .frame_start(frame_start),
                    .sdo(adc_sdo), .convst(adc_convst), .sck(adc_sck), .sdi(adc_sdi), .pcm(pcm));
    // The FIR result is ready before the following I2S frame boundary.
    wire signed [15:0] filtered_pcm;
    stream_fir filter (
        .clk(audio_clk), .reset(!audio_ready[1]), .start(frame_start),
        .sample(input_pcm), .wet(filtered_pcm)
    );
    wire signed [15:0] effects_input = audio_sw[0] ? filtered_pcm : input_pcm;
    wire signed [15:0] output_pcm;
    guitar_effects effects (
        .clk(audio_clk), .reset(!audio_ready[1]), .frame_start(frame_start),
        .distortion(audio_sw[1]), .reverb(audio_sw[2]), .echo(audio_sw[3]),
        .sample(effects_input), .output_pcm(output_pcm)
    );
    assign dac_mclk = audio_clk;
    tone_i2s #(.EXTERNAL_PCM(1)) serializer (
        .mclk(audio_clk), .reset(!audio_ready[1]), .frame_start(frame_start),
        .enable_tone(1'b1), .pcm(output_pcm),
        .bclk(dac_bclk), .lrclk(dac_lrclk), .sdata(dac_data)
    );

    // Capture the input and the actual speaker signal on the same timeline.
    reg [31:0] samples [0:8191];
    reg [31:0] head, head_gray;
    wire [31:0] next_head = head + 1'b1;
    always @(posedge audio_clk) begin
        if (!audio_ready[1]) begin
            head <= 0;
            head_gray <= 0;
        end else if (frame_start) begin
            samples[head[12:0]] <= {output_pcm, input_pcm};
            head <= next_head;
            head_gray <= next_head ^ (next_head >> 1);
        end
    end
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [31:0] head_meta, head_sync;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [3:0] sw_meta, sw_sync;
    reg [31:0] sample_word;
    always @(posedge clk) begin
        head_meta <= head_gray;
        head_sync <= head_meta;
        sw_meta <= sw;
        sw_sync <= sw_meta;
        sample_word <= samples[avs_address[12:0]];
    end

    // 512x384 RGB332, four pixels per bus word, doubled to 1024x768 on HDMI.
    localparam [17:0] BANK0 = 18'h08000, BANK1 = 18'h18000, BANK_WORDS = 18'd49152;
    reg [31:0] frame0 [0:49151], frame1 [0:49151];
    reg [1:0] request;
    always @(posedge clk) begin
        if (avs_write && avs_address >= BANK0 && avs_address < BANK0 + BANK_WORDS)
            frame0[avs_address - BANK0] <= avs_writedata;
        if (avs_write && avs_address >= BANK1 && avs_address < BANK1 + BANK_WORDS)
            frame1[avs_address - BANK1] <= avs_writedata;
        if (reset)
            request <= 0;
        else if (avs_write && avs_address == 3)
            request <= {1'b1, avs_writedata[0]};
    end

    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] request_meta, request_sync, visible_meta, visible_sync;
    reg [1:0] visible;
    reg [10:0] x;
    reg [9:0] y;
    reg [31:0] video_word0, video_word1;
    reg [1:0] lane;
    reg de, hs, vs;
    wire [15:0] scan_address = {y[9:1], x[9:3]};
    always @(posedge video_clk) begin
        request_meta <= request;
        request_sync <= request_meta;
        if (!video_ready[1]) begin
            x <= 0;
            y <= 0;
            visible <= 0;
        end else begin
            x <= x == 1343 ? 11'd0 : x + 1'b1;
            if (x == 1343)
                y <= y == 805 ? 10'd0 : y + 1'b1;
            if (x == 0 && y == 768)
                visible <= request_sync;
        end
        if (x < 1024 && y < 768) begin
            video_word0 <= frame0[scan_address];
            video_word1 <= frame1[scan_address];
        end
        lane <= x[2:1];
        de <= video_ready[1] && x < 1024 && y < 768;
        hs <= !(x >= 1048 && x < 1184);
        vs <= !(y >= 771 && y < 777);
    end
    always @(posedge clk) begin
        visible_meta <= visible;
        visible_sync <= visible_meta;
    end
    wire [31:0] video_word = visible[0] ? video_word1 : video_word0;
    wire [7:0] pixel = video_word[{lane, 3'b000} +: 8];
    wire [2:0] r = pixel[7:5], g = pixel[4:2];
    wire [1:0] b = pixel[1:0];
    assign hdmi_clk = ~video_clk;
    assign hdmi_de = de;
    assign hdmi_hs = hs;
    assign hdmi_vs = vs;
    assign hdmi_data = (de && visible[1]) ? {r,r,r[2:1],g,g,g[2:1],b,b,b,b} : 24'd0;

    // Read the ring at word offsets 0x2000–0x3fff.
    reg sample_read;
    reg [31:0] control_word;
    always @(posedge clk) begin
        sample_read <= avs_read && avs_address[17:13] == 5'd1;
        case (avs_address)
            0: control_word <= 32'h47545234; // GTR4
            1: control_word <= head_sync;
            2: control_word <= {26'd0, sw_sync, visible_sync};
            default: control_word <= 0;
        endcase
    end
    always @* avs_readdata = sample_read ? sample_word : control_word;
endmodule

module guitar_display_pll #(parameter M = 1, D = 1) (
    input wire clk, reset,
    output wire outclk, locked
);
    wire [4:0] clocks;
    altpll #(
        .bandwidth_type("AUTO"), .clk0_multiply_by(M), .clk0_divide_by(D),
        .clk0_duty_cycle(50), .clk0_phase_shift("0"), .compensate_clock("CLK0"),
        .inclk0_input_frequency(20000), .intended_device_family("Cyclone V"),
        .operation_mode("NORMAL"), .pll_type("AUTO"), .port_locked("PORT_USED"), .width_clock(5)
    ) pll (.inclk({1'b0, clk}), .areset(reset), .clk(clocks), .locked(locked));
    assign outclk = clocks[0];
endmodule
