// ============================================================
// cache.sv — Phase 3 Direct-Mapped Data Cache (write-through, no-write-allocate)
// ============================================================
// A parameterizable direct-mapped cache placed in front of the backing data
// memory (dmem).  On a hit the data is returned immediately; on a miss the
// line is refilled word-by-word with critical-word-first bypass.  Stores go
// straight to backing memory (write-through) and, on a write hit, the cache
// data array is updated as well.
//
// FSM: IDLE -> MISS_FILL (read miss) / WRITE_READ (partial write miss) /
//      WRITE_MEM (write to backing memory) -> IDLE
//
// CPU-side protocol:
//   * Keep req_valid and all request fields stable until resp_ready.
//   * A read hit completes in IDLE (resp_ready high).
//   * A read miss completes on the final word of the line refill.
//   * A write completes after the backing-memory write is accepted.
//   * resp_ready is also high in IDLE when req_valid is low.
//
// Backing-memory protocol:
//   * mem_resp_ready means the currently presented memory operation completes
//     in this cycle.
//   * During MISS_FILL every accepted response supplies one 32-bit word.
// ============================================================

module cache #(
    parameter int NUM_SETS   = 16,
    parameter int BLOCK_SIZE = 16, // bytes per cache line
    parameter int ASSOC      = 1   // 1 = direct-mapped only
) (
    input  logic        clk,
    input  logic        rst_n,

    // CPU-side request interface
    input  logic        req_valid,
    input  logic        req_we,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [1:0]  req_size,   // 00=byte, 01=half, 10=word, 11=reserved->word
    output logic [31:0] resp_rdata,
    output logic        resp_ready,

    // Backing-memory interface
    output logic        mem_req_valid,
    output logic        mem_req_we,
    output logic [31:0] mem_req_addr,
    output logic [31:0] mem_req_wdata,
    input  logic [31:0] mem_resp_rdata,
    input  logic        mem_resp_ready
);

    // --------------------------------------------------------
    // Parameter validation
    // --------------------------------------------------------
    initial begin
        if (ASSOC != 1)
            $fatal(1, "cache: Only direct-mapped cache (ASSOC=1) is implemented");

        if (NUM_SETS < 2 || ((NUM_SETS & (NUM_SETS - 1)) != 0))
            $fatal(1, "cache: NUM_SETS must be a power of 2 and >= 2");

        if (BLOCK_SIZE < 8 || ((BLOCK_SIZE & (BLOCK_SIZE - 1)) != 0) ||
            ((BLOCK_SIZE % 4) != 0))
            $fatal(1, "cache: BLOCK_SIZE must be a power of 2, >= 8, and divisible by 4");

        if (($clog2(NUM_SETS) + $clog2(BLOCK_SIZE)) >= 32)
            $fatal(1, "cache: NUM_SETS and BLOCK_SIZE leave no room for a tag");
    end

    // --------------------------------------------------------
    // Address configuration
    // --------------------------------------------------------
    localparam int WORDS_PER_LINE = BLOCK_SIZE / 4;
    localparam int OFFSET_BITS    = $clog2(BLOCK_SIZE);
    localparam int WORD_SEL_BITS  = $clog2(WORDS_PER_LINE);
    localparam int INDEX_BITS     = $clog2(NUM_SETS);
    localparam int TAG_BITS       = 32 - INDEX_BITS - OFFSET_BITS;

    // --------------------------------------------------------
    // Cache arrays
    // --------------------------------------------------------
    logic                valid_array [NUM_SETS];
    logic [TAG_BITS-1:0] tag_array   [NUM_SETS];
    logic [31:0]         data_array  [NUM_SETS][WORDS_PER_LINE];

    // --------------------------------------------------------
    // Current CPU address decomposition (used only in IDLE)
    // --------------------------------------------------------
    logic [TAG_BITS-1:0]      req_tag;
    logic [INDEX_BITS-1:0]    req_idx;
    logic [WORD_SEL_BITS-1:0] req_word;
    logic                     hit;

    assign req_tag  = req_addr[31 : OFFSET_BITS + INDEX_BITS];
    assign req_idx  = req_addr[OFFSET_BITS + INDEX_BITS - 1 : OFFSET_BITS];
    assign req_word = req_addr[OFFSET_BITS - 1 : 2];

    assign hit = valid_array[req_idx] && (tag_array[req_idx] == req_tag);

    // --------------------------------------------------------
    // Store lane generation
    // req_wdata contains the unshifted byte/halfword in its LSBs.
    // --------------------------------------------------------
    logic [3:0]  req_be;
    logic [31:0] req_wdata_al;

    always_comb begin
        req_be       = 4'b1111;
        req_wdata_al = req_wdata;

        case (req_size)
            2'b00: begin // SB
                req_be       = 4'b0001 << req_addr[1:0];
                req_wdata_al = {4{req_wdata[7:0]}};
            end

            2'b01: begin // SH; address must be halfword-aligned
                req_be       = req_addr[1] ? 4'b1100 : 4'b0011;
                req_wdata_al = {2{req_wdata[15:0]}};
            end

            2'b10: begin // SW
                req_be       = 4'b1111;
                req_wdata_al = req_wdata;
            end

            default: begin // Reserved size is treated as a word access
                req_be       = 4'b1111;
                req_wdata_al = req_wdata;
            end
        endcase
    end

    // --------------------------------------------------------
    // Latched request information
    // --------------------------------------------------------
    /* verilator lint_off UNUSEDSIGNAL */
    // lat_addr[1:0] is the intra-word byte offset and is not used by the
    // direct-mapped datapath (only word-aligned fields are latched).  Keeping
    // the full 32-bit address simplifies the address decomposition above.
    logic [31:0] lat_addr;
    /* verilator lint_on UNUSEDSIGNAL */

    logic [31:0] lat_wdata_al;
    logic [3:0]  lat_be;
    logic        lat_wr_hit;

    logic [TAG_BITS-1:0]      lat_tag;
    logic [INDEX_BITS-1:0]    lat_idx;
    logic [WORD_SEL_BITS-1:0] lat_word;

    logic [31:0] lat_line_base;
    logic [31:0] lat_word_addr;

    assign lat_tag       = lat_addr[31 : OFFSET_BITS + INDEX_BITS];
    assign lat_idx       = lat_addr[OFFSET_BITS + INDEX_BITS - 1 : OFFSET_BITS];
    assign lat_word      = lat_addr[OFFSET_BITS - 1 : 2];
    assign lat_line_base = {lat_addr[31:OFFSET_BITS], {OFFSET_BITS{1'b0}}};
    assign lat_word_addr = {lat_addr[31:2], 2'b00};

    // --------------------------------------------------------
    // Read-modify-write mask for SB/SH
    // --------------------------------------------------------
    logic [31:0] lat_byte_mask;
    logic [31:0] lat_merged_wdata;

    assign lat_byte_mask = {
        {8{lat_be[3]}},
        {8{lat_be[2]}},
        {8{lat_be[1]}},
        {8{lat_be[0]}}
    };

    // --------------------------------------------------------
    // FSM
    // --------------------------------------------------------
    typedef enum logic [1:0] {
        IDLE,
        MISS_FILL,
        WRITE_READ,
        WRITE_MEM
    } state_t;

    state_t state, next_state;

    logic [WORD_SEL_BITS-1:0] fill_word;
    logic                     last_beat;

    assign last_beat = (fill_word == WORD_SEL_BITS'(WORDS_PER_LINE - 1));

    // --------------------------------------------------------
    // Performance counters
    // --------------------------------------------------------
    logic [31:0] rd_hit_count;
    logic [31:0] rd_miss_count;
    logic [31:0] wr_hit_count;
    logic [31:0] wr_miss_count;
    logic [31:0] hit_count;
    logic [31:0] miss_count;

    assign hit_count  = rd_hit_count + wr_hit_count;
    assign miss_count = rd_miss_count + wr_miss_count;

    // --------------------------------------------------------
    // Combinational control and outputs
    // --------------------------------------------------------
    always_comb begin
        next_state    = state;

        mem_req_valid = 1'b0;
        mem_req_we    = 1'b0;
        mem_req_addr  = 32'b0;
        mem_req_wdata = 32'b0;

        resp_rdata    = 32'b0;
        resp_ready    = 1'b0;

        case (state)
            IDLE: begin
                if (!req_valid) begin
                    resp_ready = 1'b1;
                end
                else if (!req_we) begin
                    if (hit) begin
                        resp_rdata = data_array[req_idx][req_word];
                        resp_ready = 1'b1;
                    end
                    else begin
                        next_state = MISS_FILL;
                    end
                end
                else begin
                    if (&req_be)
                        next_state = WRITE_MEM;
                    else
                        next_state = WRITE_READ;
                end
            end

            MISS_FILL: begin
                mem_req_valid = 1'b1;
                mem_req_we    = 1'b0;
                mem_req_addr  = lat_line_base + (32'(fill_word) << 2);

                // Bypass the currently returning word. Other requested words
                // have already been written into data_array on earlier beats.
                if (lat_word == fill_word)
                    resp_rdata = mem_resp_rdata;
                else
                    resp_rdata = data_array[lat_idx][lat_word];

                if (mem_resp_ready && last_beat) begin
                    resp_ready = 1'b1;
                    next_state = IDLE;
                end
            end

            WRITE_READ: begin
                mem_req_valid = 1'b1;
                mem_req_we    = 1'b0;
                mem_req_addr  = lat_word_addr;

                if (mem_resp_ready)
                    next_state = WRITE_MEM;
            end

            WRITE_MEM: begin
                mem_req_valid = 1'b1;
                mem_req_we    = 1'b1;
                mem_req_addr  = lat_word_addr;
                mem_req_wdata = lat_merged_wdata;

                if (mem_resp_ready) begin
                    resp_ready = 1'b1;
                    next_state = IDLE;
                end
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    // --------------------------------------------------------
    // Sequential state, arrays, and counters
    // --------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state            <= IDLE;
            fill_word        <= '0;

            lat_addr         <= '0;
            lat_wdata_al     <= '0;
            lat_be           <= '0;
            lat_wr_hit       <= 1'b0;
            lat_merged_wdata <= '0;

            rd_hit_count     <= '0;
            rd_miss_count    <= '0;
            wr_hit_count     <= '0;
            wr_miss_count    <= '0;

            for (int i = 0; i < NUM_SETS; i++) begin
                valid_array[i] <= 1'b0;
                tag_array[i]   <= '0;

                for (int w = 0; w < WORDS_PER_LINE; w++)
                    data_array[i][w] <= '0;
            end
        end
        else begin
            state <= next_state;

            case (state)
                IDLE: begin
                    fill_word <= '0;

                    if (req_valid) begin
                        lat_addr     <= req_addr;
                        lat_wdata_al <= req_wdata_al;
                        lat_be       <= req_be;
                        lat_wr_hit   <= hit;

                        if (req_we) begin
                            if (hit)
                                wr_hit_count <= wr_hit_count + 1'b1;
                            else
                                wr_miss_count <= wr_miss_count + 1'b1;

                            // Full-word data is ready before entering WRITE_MEM.
                            if (&req_be)
                                lat_merged_wdata <= req_wdata_al;
                        end
                        else begin
                            if (hit) begin
                                rd_hit_count <= rd_hit_count + 1'b1;
                            end
                            else begin
                                rd_miss_count <= rd_miss_count + 1'b1;
                                // Invalidate the old conflicting line immediately.
                                valid_array[req_idx] <= 1'b0;
                            end
                        end
                    end
                end

                MISS_FILL: begin
                    if (mem_resp_ready) begin
                        data_array[lat_idx][fill_word] <= mem_resp_rdata;

                        if (last_beat) begin
                            tag_array[lat_idx]   <= lat_tag;
                            valid_array[lat_idx] <= 1'b1;
                            fill_word            <= '0;
                        end
                        else begin
                            fill_word <= fill_word + 1'b1;
                        end
                    end
                end

                WRITE_READ: begin
                    if (mem_resp_ready) begin
                        lat_merged_wdata <=
                            (mem_resp_rdata & ~lat_byte_mask) |
                            (lat_wdata_al  &  lat_byte_mask);
                    end
                end

                WRITE_MEM: begin
                    if (mem_resp_ready && lat_wr_hit)
                        data_array[lat_idx][lat_word] <= lat_merged_wdata;
                end

                default: begin
                    // No operation
                end
            endcase
        end
    end

endmodule : cache
