module stream_fir (
    input wire clk,
    input wire reset,
    input wire start,
    input wire signed [15:0] sample,
    output reg valid,
    output reg signed [15:0] dry,
    output reg signed [15:0] wet
);
    reg signed [15:0] coeff [0:127];
    initial $readmemh("ip/guitar_display/coeff.hex", coeff);

    reg signed [15:0] history [0:127];
    reg [6:0] head, tap;
    reg busy;
    reg signed [39:0] sum;
    wire [6:0] index = head - tap;
    wire signed [31:0] product = history[index] * coeff[tap];
    wire signed [39:0] total = sum + product;
    wire signed [39:0] magnitude = total < 0 ? -total : total;
    wire signed [39:0] rounded = (magnitude + 40'sd16384) >>> 15;
    wire signed [39:0] scaled = total < 0 ? -rounded : rounded;
    integer i;

    always @(posedge clk) begin
        valid <= 0;
        if (reset) begin
            head <= 0;
            tap <= 0;
            busy <= 0;
            sum <= 0;
            dry <= 0;
            wet <= 0;
            for (i = 0; i < 128; i = i + 1)
                history[i] <= 0;
        end else if (start && !busy) begin
            history[head] <= sample;
            dry <= sample;
            tap <= 0;
            sum <= 0;
            busy <= 1;
        end else if (busy) begin
            sum <= total;
            tap <= tap + 1'b1;
            if (tap == 127) begin
                wet <= scaled > 40'sd32767 ? 16'h7fff :
                       scaled < -40'sd32768 ? 16'h8000 : scaled[15:0];
                head <= head + 1'b1;
                busy <= 0;
                valid <= 1;
            end
        end
    end
endmodule
