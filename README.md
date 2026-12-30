# Custom I²C Master Controller (Verilog)

A modular, memory-mapped I²C master-controller RTL project written in Verilog. The design is organized into clock/tick generation, bit-level control, byte-level sequencing, an engine wrapper, register control, and a top-level open-drain interface.

> **Project status:** This README describes the uploaded RTL files as provided. The files currently contain some naming and integration inconsistencies (listed under **Integration notes**), so the project should be reviewed and simulated before being treated as a working, synthesizable release.

## Repository contents

| File | Module | Responsibility |
|---|---|---|
| `CLK_Generator.v` | `i2c_clocktick_gen` | Generates a periodic enable tick using a programmable divider. |
| `bit_control.v` | `i2c_bit_ctrl` | Performs START, WRITE, READ, and STOP bit-level operations using a four-phase sequence. |
| `I2C_byte_control.v` | `i2c_byte_control` | Sequences byte transfers, shifts eight data bits, and handles the ninth ACK/NACK bit. |
| `I2C_Engine.v` | `i2c_engine` | Connects the byte controller, bit controller, and tick generator. |
| `I2C_Regs.v` | `i2c_regs` | Provides CPU-visible control/status/data registers and interrupt generation. |
| `I2C_Top.v` | top-level module (module name/ports to be confirmed) | Connects the register block and engine to the external SDA/SCL pins. |

## Architecture

The intended command path is:

1. The CPU writes the transmit data and command registers.
2. `i2c_regs` generates a one-cycle `cmd_go` pulse and supplies the command, data, ACK/NACK selection, and divider.
3. `i2c_byte_control` converts a byte-level request into bit-level requests.
4. `i2c_bit_ctrl` performs the requested bus operation over four phases, advancing on each generated tick.
5. The engine returns completion, received data, and ACK/NACK status to the register block.
6. The top-level module connects the controller's output-enable signals to the open-drain SDA and SCL pins.

## Command encodings

The byte-level and bit-level command encodings used in the RTL are:

| Command | Encoding | Meaning |
|---|---:|---|
| START | `2'b00` | Generate an I²C START condition. |
| WRITE | `2'b01` | Transmit a byte (byte controller) or one bit (bit controller). |
| READ | `2'b10` | Receive a byte (byte controller) or one bit (bit controller). |
| STOP | `2'b11` | Generate an I²C STOP condition. |

For a byte WRITE, the byte controller sends eight data bits and then reads the slave's ACK/NACK bit. For a byte READ, it receives eight bits and then transmits the value supplied through `ack_in`.

## Register interface

The `i2c_regs` module uses a 4-bit word-address input. The register addresses below are the values decoded by the uploaded RTL.

| Address | Register | Access | Implemented fields |
|---:|---|---|---|
| `0x0` | CTRL | R/W | Bit 0: `irq_en` |
| `0x1` | DIV | R/W | Bits `[15:0]`: clock divider; reset value `249` |
| `0x2` | TXDATA | R/W | Bits `[7:0]`: transmit data |
| `0x3` | CMD | Write | Bits `[1:0]`: command; bit 2: `ack_in` |
| `0x4` | STATUS | Read / write-one-to-clear | Bit 0: busy; bit 1: done; bit 2: NACK; bit 3: error; bit 4: RX valid |
| `0x5` | RXDATA | Read | Bits `[7:0]`: received data |

### Status and interrupt behavior

- `busy` is reported as the engine's `busy` signal OR the register block's `cmd_pending` flag.
- `done_sticky` is set when the engine asserts `done`. Writing a `1` to STATUS bit 1 clears it, unless a simultaneous `done` event takes priority.
- `nack_sticky` is set when a WRITE command completes and `ack_out` is high. Writing a `1` to STATUS bit 2 clears it.
- `error_sticky` is set when software attempts to issue a command while the controller is busy. Writing a `1` to STATUS bit 3 clears it.
- `rx_valid` is set when a READ command completes and cleared when `read_en` is asserted for RXDATA.
- `irq` is the logical AND of `irq_en` and `rx_valid`.

## Open-drain bus interface

The top-level RTL uses output-enable signals to pull SDA and SCL low or release them:

- Output-enable asserted: drive the line low.
- Output-enable deasserted: release the line to high impedance (`Z`).

External pull-up resistors are required on SDA and SCL. The controller does not actively drive either bus line high.

## Integration notes — resolve before simulation or synthesis

The uploaded files show the following issues that should be checked and corrected:

1. **Tick-generator module name mismatch:** `CLK_Generator.v` declares `i2c_clocktick_gen`, while `I2C_Engine.v` instantiates `i2c_clktick_gen`.
2. **Duplicate tick-generator logic in `bit_control.v`:** `i2c_bit_ctrl` contains an additional `i2c_tick_gen` instance that references `en` and `div`, which are not declared in that module. The engine already supplies `tick` to the bit controller, so this extra instance appears unintended.
3. **Top-level port consistency:** `I2C_Top.v` connects `.we( wen )` to the register block, while the uploaded register module declares `we`; verify the complete top-level port declarations and all instance connections together. Also verify the top-level module name and CPU-bus port names.
4. **Clock-generator instance naming:** after choosing one clock-generator module name, make the declaration and every instantiation match exactly.
5. **Clock-divider semantics:** the generator compares `counter == div_latch`; confirm whether the intended period is `div` or `div + 1` system-clock cycles and document/test that choice.
6. **I²C timing and bus behavior:** verify START/STOP sequencing, SCL low/high timing, SDA setup/hold timing, ACK/NACK polarity, clock stretching, and bus pull-ups against the intended I²C mode and timing requirements.
7. **Read-data capture and software interface:** confirm that RXDATA is sampled/held as expected and that the CPU bus read protocol asserts `read_en` for the correct cycle.

These are observations from the supplied source files, not claims that the design has passed simulation or hardware validation.

## Suggested verification plan

1. Compile all RTL files together and resolve elaboration errors.
2. Unit-test the tick generator, including reset, enable, divider changes, and minimum-divider behavior.
3. Unit-test the bit controller for START, WRITE, READ, and STOP phase timing.
4. Unit-test the byte controller for an eight-bit transfer followed by ACK and NACK handling.
5. Test the register block's reset values, register reads/writes, sticky flags, write-one-to-clear behavior, RX-valid clearing, and interrupt behavior.
6. Run an integrated testbench with an I²C slave model that can ACK, NACK, and provide read data.
7. Inspect synthesized logic and verify the design on hardware with suitable pull-up resistors and a known I²C target.

## Current limitations

The uploaded RTL does not establish support for multi-master arbitration, clock stretching, 10-bit addressing, configurable bus timing modes, or a complete CPU-bus protocol. Do not assume these features are implemented without additional RTL and verification.

## License

This project is distributed under the accompanying **Private / All Rights Reserved** license. It is not an open-source license. No permission to use, copy, modify, publish, distribute, sublicense, or commercially exploit the project is granted except where the copyright holder provides prior written permission.

See [`LICENSE.txt`](LICENSE.txt) for the full notice.

## Author / contact

Replace the copyright-holder placeholder in `LICENSE.txt` with the name or legal entity that owns the project before sharing the repository.
