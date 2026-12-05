`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: TopLevelProcessor
// Description: Single-cycle RV32I subset with memory-mapped LEDs / switches.
//              Supports: add/sub/and/or etc. (R), addi (I), lw, sw, beq, bne,
//              jal, jalr.
//////////////////////////////////////////////////////////////////////////////////

module TopLevelProcessor (
    input         clk,
    input         rst,
    input  [15:0] sw,
    output [15:0] led
);
    // ---------------- wires ----------------
    wire [31:0] pc_current, pc_next, pc_next_seq, pc_plus_4, pc_branch_target;
    wire [31:0] instruction, imm_out;
    wire [31:0] read_data_1, read_data_2, write_data_reg, wb_data;
    wire [31:0] alu_input_b, alu_result;
    wire [31:0] dmem_read_data, sw_read_data, mem_read_data;
    wire        zero_flag;

    wire        RegWrite, ALUSrc, MemRead, MemWrite, MemtoReg, Branch;
    wire [1:0]  ALUOp;
    wire [3:0]  ALUControlOut;
    wire        PCSrc;
    wire        DataMemWrite, DataMemRead, LEDWrite, SwitchReadEnable;

    // ---------------- jump decode ----------------
    wire [6:0] opcode = instruction[6:0];
    wire       is_jal  = (opcode == 7'b1101111);
    wire       is_jalr = (opcode == 7'b1100111);
    wire       is_jump = is_jal | is_jalr;

    // MainControl may not know jal/jalr, so mask its memory/branch outputs
    // for those opcodes to be safe.
    wire MemWrite_g = MemWrite & ~is_jump;
    wire MemRead_g  = MemRead  & ~is_jump;
    wire Branch_g   = Branch   & ~is_jump;

    // ---------------- PC / next-PC ----------------
    ProgramCounter pc_inst (
        .clk(clk), .reset(rst), .pc_next(pc_next), .pc(pc_current)
    );

    pcAdder pc_add_4 (.pc(pc_current), .pc_plus4(pc_plus_4));

    branchAdder pc_branch_add (
        .pc(pc_current), .imm(imm_out), .branch_target(pc_branch_target)
    );

    // BEQ: funct3[0] = 0 -> branch if zero.  BNE: funct3[0] = 1 -> branch if not zero.
    wire take_branch = Branch_g & (instruction[12] ? ~zero_flag : zero_flag);

    // jal and taken branches both go to pc + imm
    assign PCSrc = take_branch | is_jal;

    mux2 pc_src_mux (
        .d0(pc_plus_4), .d1(pc_branch_target), .sel(PCSrc), .y(pc_next_seq)
    );

    // jalr target = (rs1 + imm) with bit 0 cleared
    wire [31:0] jalr_target = (read_data_1 + imm_out) & 32'hFFFFFFFE;
    assign pc_next = is_jalr ? jalr_target : pc_next_seq;

    // ---------------- instruction memory ----------------
    InstructionMemory imem (.addr(pc_current[9:2]), .instr(instruction));

    // ---------------- control ----------------
    MainControl main_ctrl (
        .opcode(instruction[6:0]),
        .RegWrite(RegWrite), .ALUOp(ALUOp), .MemRead(MemRead),
        .MemWrite(MemWrite), .ALUSrc(ALUSrc), .MemtoReg(MemtoReg),
        .Branch(Branch)
    );

    // funct7[5] only means SUB for R-type (opcode bit 5 = 1). For ADDI it is just
    // an immediate bit (e.g. addi x1,x0,-1), so it must be masked out.
    ALUControl alu_ctrl (
        .ALUOp(ALUOp),
        .funct3(instruction[14:12]),
        .funct7_5(instruction[30] & instruction[5]),
        .ALUControl(ALUControlOut)
    );

    // ---------------- register file ----------------
    // jal/jalr write the return address (pc+4) to rd (skip if rd = x0)
    wire reg_we = RegWrite | (is_jump & (instruction[11:7] != 5'd0));

    RegisterFile reg_file (
        .clk(clk), .rst(rst), .WriteEnable(reg_we),
        .rs1(instruction[19:15]), .rs2(instruction[24:20]), .rd(instruction[11:7]),
        .writeData(write_data_reg),
        .readData1(read_data_1), .readData2(read_data_2)
    );

    // ---------------- immediate + ALU ----------------
    immGen immediate_generator (.instr(instruction), .imm(imm_out));

    mux2 alu_src_mux (
        .d0(read_data_2), .d1(imm_out), .sel(ALUSrc), .y(alu_input_b)
    );

    ALU alu_inst (
        .A(read_data_1), .B(alu_input_b), .ALUControl(ALUControlOut),
        .ALUResult(alu_result), .Zero(zero_flag)
    );

    // ---------------- memory system (Lab 8) ----------------
    AddressDecoder addr_dec (
        .addrSel(alu_result[9:8]),
        .readEnable(MemRead_g), .writeEnable(MemWrite_g),
        .DataMemWrite(DataMemWrite), .DataMemRead(DataMemRead),
        .LEDWrite(LEDWrite), .SwitchReadEnable(SwitchReadEnable)
    );

    DataMemory dmem (
        .clk(clk), .MemWrite(DataMemWrite),
        .address(alu_result[8:0]),
        .write_data(read_data_2), .read_data(dmem_read_data)
    );

    LED_Interface led_if (
        .clk(clk), .rst(rst), .LEDWrite(LEDWrite),
        .write_data(read_data_2[15:0]), .leds(led)
    );

    Switch_Interface sw_if (.clk(clk), .switches(sw), .read_data(sw_read_data));

    assign mem_read_data = SwitchReadEnable ? sw_read_data : dmem_read_data;

    // ---------------- write-back ----------------
    mux2 wb_mux (
        .d0(alu_result), .d1(mem_read_data), .sel(MemtoReg), .y(wb_data)
    );

    // jal/jalr write pc+4 instead of the normal write-back value
    assign write_data_reg = is_jump ? pc_plus_4 : wb_data;
endmodule