<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the resolution should not exceed 1024x1024.
-->

## How it works

A 32-bit synchronous SPI ALU using 4 dedicated inputs (`enable`, `sck`, `cs_n`, `mosi`) and 4 dedicated outputs (`miso`, `carry_out`, `overflow`, `zero`). All sequential logic is synchronized exclusively on the rising edge of `sck` (`posedge sck`) with synchronous reset when `enable` is low or `cs_n` is high (`frame_active = enable & ~cs_n`).

Each transaction spans a **98-pulse SPI frame** (MSB first):
* **Pulses `0..66` (67 cycles):** Shift in a 3-bit opcode (`ADD`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SRA`) followed by two 32-bit two's-complement operands (`A[31:0]` and `B[31:0]`).
* **Pulse `66` (67th cycle):** Decodes the 67-bit command, computes the arithmetic/logic operation using 33-bit unsigned extension for exact carry/borrow detection, latches the 32-bit result and status flags (`carry_out`, `overflow`, `zero`), and drives the MSB (`bit 31`) onto `miso`.
* **Pulses `67..97` (31 cycles):** Shifts out the remaining 31 result bits (`bits 30..0`) serially on `miso`.

### Supported Opcodes (`OP[2:0]`)
* `000` (`ADD`): Signed addition `A + B`
* `001` (`SUB`): Signed subtraction `A - B`
* `010` (`AND`): Bitwise `A & B`
* `011` (`OR`): Bitwise `A | B`
* `100` (`XOR`): Bitwise `A ^ B`
* `101` (`NOT`): Bitwise inversion `~A` (unary)
* `110` (`SHL`): Logical shift left `A << 1` (unary)
* `111` (`SRA`): Arithmetic shift right `A >>> 1` (unary)

## How to test

1. Connect the ESP32 controller, 2.42" 128×64 I2C OLED display (SSD1309), four pushbuttons (`0`, `1`, `SEND`, `BACK`), and common `GND` to the 8 SPI and status flag pins (`ui_in[3:0]` and `uo_out[3:0]`), or connect any compatible SPI Master operating at 3.3 V logic levels.
2. Ensure `cs_n` is high (or `enable` is low) and apply at least 2 idle `sck` pulses before starting a frame to synchronously clear internal registers.
3. Enter the 3-bit opcode, 32-bit operand `A`, and 32-bit operand `B` via pushbuttons or serial command interface (operand `B` is skipped automatically for unary operations `NOT`, `SHL`, and `SRA`), then transmit the 98-pulse frame.
4. Read the 32-bit binary result, signed decimal value, hexadecimal value, and `C`/`V`/`Z` flags on the 128×64 OLED display or UART serial monitor (115200 baud) before `cs_n` returns high.

## External hardware

* ESP32 DevKit microcontroller (or ALU-compatible 3.3 V SPI Master device)
* 2.42" 128×64 I2C OLED display (SSD1309 controller)
* Four pushbuttons (`0`, `1`, `SEND`, `BACK`) and jumper wires with common `GND`
