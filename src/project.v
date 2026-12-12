/*
 * Copyright (c) 2024 Your Name
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_alu_32bit_spi_die (
    input  wire [7:0] ui_in,    // Entradas dedicadas del DIE
    output wire [7:0] uo_out,   // Salidas dedicadas del DIE
    input  wire [7:0] uio_in,   // GPIOs bidireccionales: ruta de entrada (no usada)
    output wire [7:0] uio_out,  // GPIOs bidireccionales: ruta de salida (fija en 0)
    output wire [7:0] uio_oe,   // GPIOs bidireccionales: habilitación de salida (0 = entrada)
    input  wire       ena,      // Habilitación global de energía del proyecto (siempre 1 activo)
    input  wire       clk,      // Reloj base de TinyTapeout (no usado; se usa SCK en ui_in[1])
    input  wire       rst_n     // Reset global activo en bajo (no usado; reset síncrono por CS_N)
);

    // ------------------------------------------------------------------------
    // 1. Mapeo de señales internas hacia los pines dedicados de entrada (ui_in)
    // ------------------------------------------------------------------------
    wire enable = ui_in[0];     // Habilitación general de la ALU (1 = activa, 0 = reinicio)
    wire sck    = ui_in[1];     // Reloj serial SPI (muestreo y actualización en flanco positivo)
    wire cs_n   = ui_in[2];     // Chip Select activo en bajo (0 = trama en curso, 1 = reposo)
    wire mosi   = ui_in[3];     // Master Out Slave In: entrada serial de datos (MSB primero)

    // ------------------------------------------------------------------------
    // 2. Códigos de operación (Opcode de 3 bits)
    //    Se usa localparam para fijar constantes internas inmutables en síntesis
    // ------------------------------------------------------------------------
    localparam [2:0] OP_ADD = 3'b000;   // Suma con signo en complemento a dos: A + B
    localparam [2:0] OP_SUB = 3'b001;   // Resta con signo en complemento a dos: A - B
    localparam [2:0] OP_AND = 3'b010;   // Operación lógica AND bit a bit: A & B
    localparam [2:0] OP_OR  = 3'b011;   // Operación lógica OR bit a bit: A | B
    localparam [2:0] OP_XOR = 3'b100;   // Operación lógica XOR bit a bit: A ^ B
    localparam [2:0] OP_NOT = 3'b101;   // Complemento lógico bit a bit sobre A: ~A
    localparam [2:0] OP_SHL = 3'b110;   // Desplazamiento lógico a la izquierda: A << 1
    localparam [2:0] OP_SRA = 3'b111;   // Desplazamiento aritmético a la derecha: A >>> 1

    // ------------------------------------------------------------------------
    // 3. Registros secuenciales internos (sin bloque initial para flujo ASIC)
    // ------------------------------------------------------------------------
    reg [65:0]         rx_shift;        // Almacena los 66 bits previos recibidos por MOSI
    reg [31:0]         tx_shift;        // Registro de desplazamiento para enviar resultado por MISO
    reg [6:0]          bit_cnt;         // Contador de ciclos SPI dentro de la trama (0 a 98)
    reg [31:0]         alu_result;      // Resultado retenido para evaluar la bandera zero
    reg                miso;            // Registro de salida serial (Master In Slave Out)
    reg                carry_out;       // Bandera de acarreo / préstamo / bit desplazado
    reg                overflow;        // Bandera de desbordamiento aritmético (complemento a 2)

    // ------------------------------------------------------------------------
    // 4. Señales auxiliares combinacionales de decodificación y cálculo
    // ------------------------------------------------------------------------
    reg [2:0]          op_reg;          // Opcode extraído de los 3 bits más significativos
    reg signed [31:0]  a_reg;           // Operando A con signo de 32 bits
    reg signed [31:0]  b_reg;           // Operando B con signo de 32 bits

    reg [31:0]         next_result;     // Resultado combinacional calculado antes de registrar
    reg                next_carry;      // Acarreo combinacional calculado antes de registrar
    reg                next_overflow;   // Desbordamiento combinacional antes de registrar

    // Señal de control de trama: activa solo si el bloque está habilitado y CS_N = 0
    wire frame_active = enable & ~cs_n;

    // Concatenación del historial (66 bits) + bit entrante actual en MOSI (1 bit) = 67 bits:
    // rx_next[66:64] = OP[2:0] | rx_next[63:32] = A[31:0] | rx_next[31:0] = B[31:0]
    wire [66:0] rx_next = {rx_shift, mosi};

    // Extensión a 33 bits sin signo para capturar exactamente el bit de acarreo/préstamo (bit 32)
    wire [32:0] add_u33 = {1'b0, rx_next[63:32]} + {1'b0, rx_next[31:0]};
    wire [32:0] sub_u33 = {1'b0, rx_next[63:32]} - {1'b0, rx_next[31:0]};

    // ------------------------------------------------------------------------
    // 5. Bloque combinacional de la ALU (ejecución aritmética y lógica)
    // ------------------------------------------------------------------------
    always @(*) begin
        // Separación de campos de la trama de entrada
        op_reg        = rx_next[66:64];
        a_reg         = rx_next[63:32];
        b_reg         = rx_next[31:0];

        // Valores por defecto para evitar latches no deseados
        next_result   = 32'd0;
        next_carry    = 1'b0;
        next_overflow = 1'b0;

        case (op_reg)
            OP_ADD: begin
                next_result   = add_u33[31:0];
                next_carry    = add_u33[32];
                // Overflow en suma: operandos de igual signo producen resultado de signo opuesto
                next_overflow = (a_reg[31] == b_reg[31]) && (next_result[31] != a_reg[31]);
            end
            OP_SUB: begin
                next_result   = sub_u33[31:0];
                next_carry    = sub_u33[32];
                // Overflow en resta: operandos de distinto signo producen resultado con signo de B
                next_overflow = (a_reg[31] != b_reg[31]) && (next_result[31] != a_reg[31]);
            end
            OP_AND: begin
                next_result   = a_reg & b_reg;
            end
            OP_OR: begin
                next_result   = a_reg | b_reg;
            end
            OP_XOR: begin
                next_result   = a_reg ^ b_reg;
            end
            OP_NOT: begin
                next_result   = ~a_reg;
            end
            OP_SHL: begin
                next_carry    = a_reg[31];               // El MSB saliente pasa a carry_out
                next_result   = {a_reg[30:0], 1'b0};     // Desplazamiento a la izquierda rellenando con 0
                next_overflow = (a_reg[31] != a_reg[30]); // Cambia el bit de signo al desplazar
            end
            OP_SRA: begin
                next_carry    = a_reg[0];                // El LSB saliente pasa a carry_out
                next_result   = a_reg >>> 1;             // Desplazamiento aritmético conservando signo
            end
            default: begin
                next_result   = 32'd0;
            end
        endcase
    end

    // ------------------------------------------------------------------------
    // 6. Máquina de estados / Control secuencial SPI (flanco ascendente de SCK)
    //    - Pulsos 0..65  (66 ciclos): desplaza bits de entrada hacia rx_shift.
    //    - Pulso  66     (67º ciclo): captura el último bit de B, congela resultado
    //                                 y banderas, y saca el MSB (bit 31) por MISO.
    //    - Pulsos 67..97 (31 ciclos): desplaza los bits restantes [30:0] por MISO.
    // ------------------------------------------------------------------------
    always @(posedge sck) begin
        if (!frame_active) begin
            // Reinicio síncrono cuando CS_N = 1 o ENABLE = 0
            rx_shift   <= 66'd0;
            tx_shift   <= 32'd0;
            bit_cnt    <= 7'd0;
            alu_result <= 32'd0;
            carry_out  <= 1'b0;
            overflow   <= 1'b0;
            miso       <= 1'b0;
        end else begin
            if (bit_cnt < 7'd66) begin
                // Fase de recepción (primeros 66 bits)
                rx_shift <= rx_next[65:0];
                bit_cnt  <= bit_cnt + 7'd1;
                miso     <= 1'b0;
            end else if (bit_cnt == 7'd66) begin
                // Pulso 66: llega el bit 67 (LSB de B); se evalúa y se emite bit 31 del resultado
                rx_shift   <= rx_next[65:0];
                alu_result <= next_result;
                carry_out  <= next_carry;
                overflow   <= next_overflow;
                miso       <= next_result[31];
                tx_shift   <= {next_result[30:0], 1'b0};
                bit_cnt    <= bit_cnt + 7'd1;
            end else if (bit_cnt <= 7'd97) begin
                // Fase de transmisión (bits 30 down to 0 del resultado)
                miso     <= tx_shift[31];
                tx_shift <= {tx_shift[30:0], 1'b0};
                bit_cnt  <= bit_cnt + 7'd1;
            end else begin
                // Pulsos extra después del ciclo 97 mantienen MISO en bajo sin corromper registros
                miso     <= 1'b0;
            end
        end
    end

    // Bandera Zero combinacional sobre el resultado congelado (activa solo si enable = 1)
    wire zero = enable ? (alu_result == 32'd0) : 1'b0;

    // ------------------------------------------------------------------------
    // 7. Asignación de salidas dedicadas (uo_out) y desactivación de GPIOs
    // ------------------------------------------------------------------------
    assign uo_out[0]   = miso;
    assign uo_out[1]   = carry_out;
    assign uo_out[2]   = overflow;
    assign uo_out[3]   = zero;
    assign uo_out[7:4] = 4'b0000;   // Salidas no utilizadas fijadas a 0 lógico

    assign uio_out = 8'b00000000;   // Salidas bidireccionales en 0
    assign uio_oe  = 8'b00000000;   // GPIOs configurados como entrada (alta impedancia)

    // Reducción AND de señales no utilizadas para evitar warnings en Verilator/Yosys
    wire _unused = &{clk, rst_n, ena, ui_in[7:4], uio_in, 1'b0};

endmodule
