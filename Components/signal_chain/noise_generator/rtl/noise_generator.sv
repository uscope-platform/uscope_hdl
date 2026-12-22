`timescale 10ns / 1ns
`include "helpers.svh"

module noise_generator #(
    OUTPUT_WIDTH = 32,
    parameter GAUSSIAN_OUT = 1,
    parameter LFSR_WIDTH = 21,
    parameter N_PRBS_GENERATORS = 16,
    parameter [LFSR_WIDTH-1:0] INITIAL_STATE [N_PRBS_GENERATORS-1:0] = '{
        21'b000010000000100000001,
        21'b000000010000001000000,
        21'b000010100000000000100,
        21'b000000000110000000000,
        21'b000100000000000001000,
        21'b100000000100010000000,
        21'b000001001110000000000,
        21'b000010000000000010001,
        21'b000000000001000000100,
        21'b000000010000000010000,
        21'b000000100000010000000,
        21'b010000000000000001000,
        21'b100100000000000001100,
        21'b000000000001000100000,
        21'b010010000000000000000,
        21'b000000001010100000000
    },
    N_OUTPUTS = 16,
    FLOAT_OUT = 0
)(
    input wire clock,
    input wire reset,
    input wire trigger,
    output wire active,
    axi_lite.slave axi_in,
    axi_stream.master data_out
);

    typedef struct {
        reg [31:0] active_outputs;
        reg [31:0] output_dest [N_OUTPUTS];
    } noise_generator_registers;
    
    noise_generator_registers registers;


    axil_simple_register_cu #(
        .READ_TYPE(noise_generator_registers),
        .WRITE_TYPE(noise_generator_registers),
        .ADDRESS_MASK('hff)
    ) CU (
        .clock(clock),
        .reset(reset),
        .input_registers(registers),
        .output_registers(registers),
        .axil(axi_in)
    );

    axi_stream generator_out();
    axi_stream reg_in();


    generate 
        if(FLOAT_OUT)begin

            fp_itf #(
                .FIXED_POINT_Q015(1),
                .INPUT_WIDTH(16)
            ) itf (
                .clock(clock),
                .reset(reset),
                .in(generator_out),
                .out(reg_in)
            );

        end else begin

            assign reg_in.user = generator_out.user;
            assign reg_in.data = generator_out.data;
            assign reg_in.dest = generator_out.dest;
            assign reg_in.valid = generator_out.valid;
            assign reg_in.tlast = generator_out.tlast;
            assign generator_out.ready = reg_in.ready;
        end

    endgenerate

    axis_skid_buffer #(
        .REGISTER_OUTPUT(1),
        .LATCHING(0)
    ) output_reg (
        .clock(clock),
        .reset(reset),
        .axis_in(reg_in),
        .axis_out(data_out)
    );

    assign active = |registers.active_outputs;



    localparam polynomial = 'h281000;


    reg [LFSR_WIDTH-1:0] state_reg [N_PRBS_GENERATORS-1:0] = INITIAL_STATE;
    wire [LFSR_WIDTH-1:0] state_out [N_PRBS_GENERATORS-1:0];

    wire [N_PRBS_GENERATORS-1:0] generators_out;

    // the inverse cdf is odd: erf[i] = -erf[65535-i], so only the upper half (the positive values, 0 to 32767) is stored
    reg [14:0] gaussian_erf [32767:0];

    initial begin
        $readmemh("erf_half.mem", gaussian_erf);
    end


    enum reg {
        idle = 0,
        working = 1
    } state = idle;

    reg[7:0] output_counter = 0;

    initial begin
        generator_out.valid = 1'b0;
        generator_out.tlast = 1'b0;
        generator_out.data = 0;
        generator_out.dest = 0;
        generator_out.user = get_axis_metadata(16, 0, 0);
    end
    // the msb is the sign: the upper half is read directly, the lower one is the negated mirror image (65535-i is ~i[14:0] in the upper half)
    wire [14:0] erf_address = generators_out[15] ? generators_out[14:0] : ~generators_out[14:0];
    wire [14:0] erf_magnitude = gaussian_erf[erf_address];
    wire [15:0] erf_value = generators_out[15] ? {1'b0, erf_magnitude} : -{1'b0, erf_magnitude};
    wire [15:0] noise_gen_out = GAUSSIAN_OUT == 1 ? erf_value : generators_out;
    generate
        genvar i;

        for(i = 0; i < N_PRBS_GENERATORS; i++) begin

            lfsr # (
                .LFSR_WIDTH(21),
                .LFSR_POLY(polynomial),
                .LFSR_CONFIG("FIBONACCI"),
                .LFSR_FEED_FORWARD(0),
                .REVERSE(0),
                .DATA_WIDTH(1),
                .STYLE("AUTO")
            ) source (
                .clock(clock),
                .reset(reset),
                .data_in(1'b0),
                .state_in(state_reg[i]),
                .data_out(generators_out[i]),
                .state_out(state_out[i])
            );
        end
    endgenerate

    always_ff@(posedge clock) begin
        generator_out.valid <= 1'b0;
        generator_out.tlast <= 1'b0;
        if(~reset) begin
            for (int k = 0; k < N_PRBS_GENERATORS; k++)
                state_reg[k] <= INITIAL_STATE[k];
        end else begin
            case (state)
                idle:begin
                    if(trigger & |registers.active_outputs) begin
                        state <= working;
                        output_counter <= 0;
                    end
                end
                working: begin
                    if(output_counter == registers.active_outputs-1)begin
                        state <= idle;
                        generator_out.tlast <= 1'b1;
                    end else begin
                        output_counter <= output_counter + 1;
                    end
                    if(generator_out.ready)begin
                        for (int k = 0; k < N_PRBS_GENERATORS; k++)
                            state_reg[k] <= state_out[k];
                        generator_out.data <= {{generator_out.DATA_WIDTH-16{noise_gen_out[15]}}, noise_gen_out};
                        generator_out.dest <= registers.output_dest[output_counter];
                        generator_out.valid <= 1'b1;
                    end
                end
            endcase
        end
    end

endmodule



 /**
    {
        "name": "noise_generator",
        "alias": "noise_generator",
        "type": "parametric_peripheral",
        "registers":[
            {
                "name": "enable",
                "n_regs": ["1"],
                "description": "Write 1 to a bit in this register to enable the corresponding channel",
                "direction": "RW",
                "fields":[]
            },
            {
                "name": "dest_$",
                "n_regs": ["N_OUTPUTS"],
                "description": "Value of the destination field for channel $",
                "direction": "RW",
                "fields":[]
            }
        ]
    }
 **/
