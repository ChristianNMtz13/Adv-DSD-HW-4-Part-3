`timescale 1ns/1ps

module TOP #(
    parameter CLK_FREQ = 100_000_000,
    parameter BAUD_RATE = 9600,
    parameter ADDR_WIDTH = 6 // 64 entries for 128 bytes
    )(
    input wire Clock, // system clock
    input wire RX, // UART serial input
    input wire [ADDR_WIDTH-1:0] ReadAddress, // external read address
    output wire [15:0] ReadData // data read from RAM
    );
    // Internal signals
    wire [7:0] rx_result;
    wire rx_done;
    wire [15:0] ram_write_data;
    wire [ADDR_WIDTH-1:0] ram_write_addr;
    wire ram_write_en;
    // -------------------------------
    // UART Receiver
    // -------------------------------
    UART_Receiver #(
    .CLK_FREQ(CLK_FREQ),
    .BAUD_RATE(BAUD_RATE)
    ) uart_rx (
    .clk(Clock),
    .rx(RX),
    .result(rx_result),
    .done(rx_done)
    );
    // -------------------------------
    // Receiver-RAM Interface
    // -------------------------------
    Receiver_Ram_Interface #(
    .ADDR_WIDTH(ADDR_WIDTH)
    ) rx_ram_if (
    .clk(Clock),
    .result(rx_result),
    .done(rx_done),
    .write_data(ram_write_data),
    .write_addr(ram_write_addr),
    .write_en(ram_write_en)
    );
    // -------------------------------
    // RAM
    // -------------------------------
    RAM #(
    .DATA_WIDTH(16),
    .ADDR_WIDTH(ADDR_WIDTH)
    ) ram (
    .clk(Clock),
    .WriteEnable(ram_write_en),
    .WriteAddress(ram_write_addr),
    .WriteData(ram_write_data),
    .ReadEnable(1'b1), // always enabled read
    .ReadAddress(ReadAddress),
    .ReadData(ReadData)
    );
endmodule

module UART_Receiver #(
    parameter CLK_FREQ = 100_000_000, // FPGA clock frequency (Hz)
    parameter BAUD_RATE = 9600 // UART baud rate
    )(
    input wire clk, // FPGA system clock
    input wire rx, // serial input line
    output reg [7:0] result, // received data byte
    output reg done // high when a full byte is received
    );
    reg [3:0] state = 0;
    reg [31:0] count = 0;
    reg [7:0] index = 0;
    reg [7:0] result_internal = 0;
    reg [1:0] rx_sampled = 0;
    initial begin
        result = 0;
        done = 0;
    end
    localparam integer T = CLK_FREQ / BAUD_RATE;
    
    always @(posedge clk) begin
        if(state == 0) begin
            rx_sampled[1] <= rx_sampled[0];
            rx_sampled[0] <= rx;
            if(rx_sampled == 2'b10) state <= 1;
        end
        if(state == 1) begin
            count <= count + 1;
            if(count == T/2) begin
                state <= 2;
                count <= 0;
            end
        end
        if(state == 2) begin
            count <= count + 1;
            if(count == T) begin
                if(index != 7) begin
                    count <= 0;
                    result_internal[index] <= rx;
                    index <= index + 1;
                    state <= 2;
                end
                if(index == 7) begin
                    count <= 0;
                    result <= {rx,result_internal[6:0]};
                    index <= 0;
                    state <= 3;
                end
            end
        end
        if(state == 3) begin
            count <= count + 1;
            if(count == T) begin
                if(index != 1) begin
                    count <= 0;
                    index <= index + 1;
                    state <= 3;
                end
                if(index == 1) begin
                    count <= 0;
                    index <= 0;
                    state <= 4;
                end
            end
        end
        if(state == 4) begin
            count <= count + 1;
            if(count == 10) done <= 1;
            if(count == 11) begin
                state <= 0;
                count <= 0;
                index <= 0;
                result_internal <= 0;
                rx_sampled <= 0;
                done <= 0;
            end
        end
    end
endmodule

module Receiver_Ram_Interface #(
    parameter ADDR_WIDTH = 7 // enough for 128 / 2 = 64 words
    )(
    input wire clk, // system clock
    input wire [7:0] result, // incoming UART byte
    input wire done, // strobe: new byte ready
    output reg [15:0] write_data, // 16-bit word to RAM
    output reg [ADDR_WIDTH-1:0] write_addr, // RAM address
    output reg write_en // RAM write enable
    );
    reg [7:0] stored_byte = 0;
    reg [3:0] done_index = 0;
    reg [ADDR_WIDTH-1:0] count = 0;
    reg [ADDR_WIDTH-1:0] count2 = 0;
    reg [3:0] state = 0;
    initial begin
        write_data = 0;
        write_addr = 0;
        write_en = 0;
    end
    always @(posedge clk) begin
        if(state == 0) begin
            if(done == 1) begin
                if(done_index == 0) begin
                stored_byte <= result;
                done_index <= done_index + 1;
                end
                if(done_index == 1) begin
                write_data <= {stored_byte,result};
                write_addr <= count;
                if(count != 63) count <= count + 1;
                if(count == 63) count <= 0;
                state <= 1;
                done_index <= 0;
                end
            end
        end
        
        if(state == 1) begin
            count2 <= count2 + 1;
            if(count2 == 10) write_en <= 1;
            if(count2 == 11) begin
            write_en <= 0;
            count2 <= 0;
            state <= 0;
            end
        end
    end
endmodule

module RAM #(
    parameter DATA_WIDTH = 16, // word width (bits)
    parameter ADDR_WIDTH = 6 // depth = 2^ADDR_WIDTH
    )(
    input wire clk, // system clock
    // Write interface
    input wire WriteEnable, // write enable
    input wire [ADDR_WIDTH-1:0] WriteAddress, // write address
    input wire [DATA_WIDTH-1:0] WriteData, // write data
    // Read interface
    input wire ReadEnable, // read enable
    input wire [ADDR_WIDTH-1:0] ReadAddress, // read address
    output reg [DATA_WIDTH-1:0] ReadData // read data
    );
    // Memory array
    reg [DATA_WIDTH-1:0] mem [0:(1<<ADDR_WIDTH)-1];
    // Write operation
    always @(posedge clk) begin
    if (WriteEnable)
    mem[WriteAddress] <= WriteData;
    end
    // Read operation (synchronous)
    always @(posedge clk) begin
        if (ReadEnable)
        ReadData <= mem[ReadAddress];
    end
endmodule