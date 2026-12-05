module audio_tone (
    input wire clk_50,
    input wire sw0,
    input wire sw1,
    input wire adc_sdo,
    output wire adc_convst,
    output wire adc_sck,
    output wire adc_sdi,
    input wire key0_n,
    output wire dac_mclk,
    output wire dac_bclk,
    output wire dac_lrclk,
    output wire dac_data
);
    wire [4:0] pll_clocks;
    wire locked;
    wire audio_clock = pll_clocks[0];

    // 50 MHz * 29 / 118 = 12.2881356 MHz (about +11 ppm).
    altpll #(
        .bandwidth_type("AUTO"),
        .clk0_divide_by(118),
        .clk0_multiply_by(29),
        .clk0_duty_cycle(50),
        .clk0_phase_shift("0"),
        .compensate_clock("CLK0"),
        .inclk0_input_frequency(20000),
        .intended_device_family("Cyclone V"),
        .operation_mode("NORMAL"),
        .pll_type("AUTO"),
        .port_locked("PORT_USED"),
        .width_clock(5)
    ) audio_pll (
        .inclk({1'b0, clk_50}),
        .areset(!key0_n),
        .clk(pll_clocks),
        .locked(locked)
    );

    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] pll_ready = 2'b00;
    always @(posedge audio_clock or negedge locked) begin
        if (!locked)
            pll_ready <= 2'b00;
        else
            pll_ready <= {pll_ready[0], 1'b1};
    end

    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] enable_sync = 2'b00;
    always @(posedge audio_clock)
        enable_sync <= {enable_sync[0], sw0};

    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] tone_sync = 2'b00;
    always @(posedge audio_clock)
        tone_sync <= {tone_sync[0], sw1};

    wire frame_start;
    wire [15:0] guitar_pcm;
    guitar_adc input_path (
        .clk(audio_clock), .reset(!pll_ready[1]), .frame_start(frame_start),
        .sdo(adc_sdo), .convst(adc_convst), .sck(adc_sck), .sdi(adc_sdi),
        .pcm(guitar_pcm)
    );

    assign dac_mclk = audio_clock;

    wire tone_bclk, tone_lrclk;
    wire tone_data, guitar_data;
    reg use_tone;
    always @(posedge audio_clock) begin
        if (!pll_ready[1])
            use_tone <= 1'b0;
        else if (frame_start)
            use_tone <= tone_sync[1];
    end
    assign dac_data = use_tone ? tone_data : guitar_data;

    tone_i2s #(.PULSED_TONE(1)) tone_source (
        .mclk(audio_clock), .reset(!pll_ready[1]),
        .enable_tone(enable_sync[1] && tone_sync[1]), .pcm(16'h0000),
        .bclk(tone_bclk), .lrclk(tone_lrclk), .sdata(tone_data),
        .frame_start()
    );

    tone_i2s #(.EXTERNAL_PCM(1)) transmitter (
        .mclk(audio_clock),
        .reset(!pll_ready[1]),
        .enable_tone(enable_sync[1]),
        .bclk(dac_bclk),
        .lrclk(dac_lrclk),
        .sdata(guitar_data),
        .pcm(guitar_pcm),
        .frame_start(frame_start)
    );
endmodule
