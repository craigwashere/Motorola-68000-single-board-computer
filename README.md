# Motorola-68000-single-board-computer
Information about a single board computer based on Motorola 68000 microprocessor

![image](Pictures/Entire%20Board.jpg)
I built this board as part of a class almost 30 years ago. I had it on a resume I used for a mock interview and I was asked about it. Unfortunately, I couldn't answer many questions about it, so I asked ChatGPT. With its help, I managed to recreate the source firmware.

This was a wire-wrapped 68000 single-board computer built for an electrical engineering course at the University of Nevada, Reno. It ran a menu-driven program from EPROM. A dedicated text terminal provided the keyboard and screen, and an LED bar graph on the board could display an animated cursor.

The startup banner credits “THREE STOOGES COMPUTER COMPANY.” The menu items and error messages are, admittedly, crass humor, but funny at the time. My lab partner and I wrote 2 or 3 legitimate lab reports, but remarked our wire-wrapping resembled 3 Stooges' Moe's hair style in one report and subsequent lab reports snowballed in to jokes. Our lab instructor enjoyed our humor.

This computer was, more than likely, connected to some dumb terminal. I don't recall any information about it, but from the source file it seems to be 9600 baud, no parity, 8 data bits, and 1 stop bit .

## Architecture
![](Pictures/Motorola%2068000%20SBC%20architecture.png)
The dashed connections represent probable wiring that still requires physical verification. The 74ALS373's assignment to the LED display also remains inferred.

### EPROM and SRAM
The original assumption that both memory types operate in pairs appears correct.
| Component | Upper data byte | Lower data byte |
|  --- | --- | --- |
| EPROM | TMS2732A | TMS2732A |
| SRAM | GM76C28A-10 | GM76C28A-10 |
| Data lines | D15–D8 | D7–D0 |
| Byte addresses | Even | Odd |

This is consistent with the 68000's 16-bit external data bus and the installed memory capacities.

### MC68681 DUART
The disassembly establishes the following register assignments.
| Address | Read | Write |
|  --- | --- | --- |
| $4001 | Mode register A | Mode register A |
| $4003 | Status register A | Clock select register A |
| $4005 | — | Command register A |
| $4007 | Receive buffer A | Transmit buffer A |
| $4009 | Input port change register | Auxiliary control register |

The odd addresses strongly indicate that the DUART is connected to D7–D0, using the lower data strobe (/LDS).

We also established that the firmware uses polling for terminal communication.

# LED bar graph and 74ALS373
```move.b  (CURSOR_STATE).W,(LED_OUTPUT).L```

Where:
```LED_OUTPUT  EQU  $8000```

Because $8000 is an even address and the instruction performs a byte write, the processor places the data on D15–D8, using the upper data strobe (/UDS).

Consequently, the probable wiring is:
| Device | Data lines | Strobe |
| --- | --- | --- |
| MC68681 | D7–D0 | /LDS |
| 74ALS373 | D15–D8 | /UDS |

The latch would retain the LED pattern while the processor performs other operations.

The firmware confirms the separate memory-mapped LED output. Physical tracing would confirm that the 74ALS373 implements it.

## Address decoding
The corrected addresses reveal a remarkably simple pattern.
| Device | Base address | A15 | A14 | A13 |
| --- | --- | --- | --- | --- |
| EPROM | $0000 | 0 | 0 | 0 |
| SRAM | $2000 | 0 | 0 | 1 |
| DUART | $4000 | 0 | 1 | 0 |
| LED | $8000 | 1 | 0 | 0 |

## Additional discoveries from the firmware
We now know considerably more about the software architecture as well.
| Address | Purpose |
| --- | --- |
| $0000 | Initial supervisor stack pointer |
| $0004 | Reset vector |
| $0008 | Bus error vector |
| $000C | Address error vector |
| $0010 | Illegal instruction vector |
| $0080 | Reset handler |
| $20F0 | Cursor mode |
| $20F2 | Character buffer |
| $20F6 | Cursor animation state |
| $20F8 | Cursor delay |
| $2FE0 | Stack pointer established by reset handler |
| $2FFE | Initial stack pointer from reset vector |
| $2FFF | Last byte of SRAM |

There is also an important distinction between the two stack addresses. The processor initially loads $2FFE from the vector table, but the reset handler immediately executes:
```movea.l  #$2FE0,SP```

Both addresses are therefore correct. I don't know why we change the stack pointer. 

## What happens when you press a key

While it's waiting, the cursor will change 'rotate' between - \ | / characters.

The terminal sends a serial character over RS-232. The DS14C232CN converts the electrical signal to logic levels. Channel A of the MC68681P assembles the incoming bits into a byte. The CPU checks the status register, reads the byte and stores it in RAM. At the menu, a valid digit selects a routine from a table of six addresses. Text returns to the terminal through the same chips in reverse order.

## Component guide

| Component | Role on the board |
|  --- | --- |
| Two TMS2732A-45JL EPROMs | Each holds 4 KiB without power. Together they provide 8 KiB of storage, split into even and odd bytes of each 16-bit word.|
| Two GM76C28A-10 SRAMs | Each provides 2 KiB of writable memory. The 4 KiB pair holds the stack, received characters and cursor settings. |
| 74MCTLS164N | 8-Bit parallel out shift register |
| DM74ALS138N | A 3-to-8 decoder. It can turn three address bits and enable signals into individual chip selects. |
| 74ALS373 | An eight-bit latch that can hold a value after the CPU finishes a write. It likely keeps the LED pattern stable between updates. |
| GAL20V8B | Programmable logic, likely involved in selecting devices or coordinating bus cycles. Its programmed equations remain unknown. |
| TS68000CP10 | 10 MHz processor with a 16-bit data bus. It executes the firmware and accesses memory and peripherals by address. |
| DS14C232CN | Converts between logic levels and RS-232 voltages in both directions for serial communication. |
| MC68681P DUART |Provides two serial channels, a counter/timer and general-purpose I/O. For this project, we only used 1 channel. |
| Clock oscillator | CPU clock generation |
| SN74ALS04N | Six inverters that reverse signal polarity. |
| SN74LS74N | dual D flip-flop logic |
| LED bar graph | Displays the pattern written to address $8000. The firmware changes the pattern over time. |
| Red and yellow resistor packs | Group several resistors in each package. Likely uses include limiting LED current and pulling idle signal lines to a defined level. Wiring determines which applies. |
| Blue 26-pin header | Communicate with board. At least eight wires were traced directly from the second connector to the DUART. That makes general-purpose I/O plausible. |

## Memory map from the reconstructed firmware

| Hex address | Evidence and use |
| --- | --- |
| $0000–$1FFF | EPROM window based on capacity and reset vectors. At reset, the CPU reads the initial stack pointer from $0000 and the startup routine’s address from $0004. |
| $2000–$2FFF | The RAM test covers this 4 KiB range. The stack starts at $2FFE. Cursor mode, character buffer, pattern and delay occupy $20F0, $20F2, $20F6 and $20F8 respectively. |
| $4001–$4009 at odd addresses | DUART registers used by the program. Reading $4003 returns status. Writing there selects the clock. Reading $4007 receives a byte and writing there transmits one.|
| $8000 | A byte write updates the LED display. |

## What the six commands do

1. Echo characters back to the terminal until Escape.
2. Set the cursor rate by changing the delay between updates.
3. Test RAM by saving each byte, writing $55, reading it back and restoring the original byte on a match. The routine starts at $2FFF and works downward.
4. Show decimal codes for typed characters.
5. Show hexadecimal codes for typed characters.
6. Switch the cursor between the LED bar graph and the terminal.

## The genius of the firmware
One particular note of the firmware is the command dispatcher. It's essentially an array of function pointers, very similar to C or C++. Each entry contains the 32-bit address of a command handler. Since the labels are already defined, we can define a memory block of their addresses:

```
COMMAND_TABLE:
	DC.L    CHAR_ECHO           ; Command 1 - Character echo
	DC.L    SET_CURSOR_RATE     ; Command 2 - Set cursor speed
	DC.L    RAM_TEST            ; Command 3 - RAM diagnostics
	DC.L    DEC_MODE            ; Command 4 - Decimal display
	DC.L    HEX_MODE            ; Command 5 - Hexadecimal display
	DC.L    TOGGLE_CURSOR_MODE  ; Command 6 - Toggle LED/terminal
```

### How the dispatch mechanism works
Suppose the user enters '4' to select decimal mode.

| Instruction | Result |
| --- | --- |
| CLR.L D0 | D0 = $00000000 |
| MOVE.B CHAR_BUF,D0 | D0 = $00000034 (ASCII '4') |
| SUBI.B #'1',D0 | D0 = $00000003 |
| MOVEA.L #COMMAND_TABLE,A0 | A0 = $0000012C |
| LSL.L #2,D0 | D0 = $0000000C |
| ADDA.L D0,A0 | A0 = $00000138 |
| MOVEA.L (A0),A1 | A1 = $00000622 |
| JMP (A1) | PC = $00000622 |

Execution then continues at the DEC_MODE label.

The ```LSL.L #2,D0``` instruction is necessary because each table entry occupies four bytes.

We use ```JUMP``` instead of ```JSR``` because we pushed the address of the menu on the stack. ```RTS``` pops the address off the stack, ```JSR``` would push an additional wrong address on to the stack.

Honestly, I'm not sure if this was written or the assmebler optimized it. Considering it was written late 1998, maybe unlikely. However, my then partner is now Senior Developer somewhere, so, he could have written it.

### Decimal Mode
Also of interest is the printing of decimal equivalent characters. Not as clever as the command dispatcher, but clever nonetheless. 

The character is read in to D7. After the usual checks, we divide by 100. After division, the quotent is in the lower order byte D7 and the remainder is in upper order of D7.

```PRINT_DECIMAL_DIGIT``` copies all 4 bytes of D7 to D6, strips the high byte, and rolls the bits 2 bytes. In the ```DEC_MODE``` function, we divide by 10, again doing the quotient/remainder hokey-pokey before printing the digit, that also does its dance. The we just add '0' to get a printable digit and write it, just like ```PRINT_DECIMAL_DIGIT```.

## GAL20V8B
The Lattice chip near the CPU appears to be a GAL20V8B, a Generic Array Logic device. (PLD)

This is an early form of electrically reprogrammable digital logic with eight configurable output logic macrocells. The GAL functions as the board's bus controller, providing memory control, LED latch control, wait-state timing control, and bus-cycle acknowledgment.

![](Pictures/GAL20V8B.png)

### Memory control
```
ODD_WE_N  = !(!RD_WR & !LDS_N);
ODD_OE_N  = !( RD_WR & !LDS_N);

EVEN_WE_N = !(!RD_WR & !UDS_N);
EVEN_OE_N = !( RD_WR & !UDS_N);
```
These four equations implement the MC68000's byte-lane control. With the signals being active low, we strobe /LDS to read/write even bytes, /UDS to read/write odd bytes, neither for both.

(Chip select is handled through the 3-to-8 decoder.)

### LED latch control
A write to the upper byte lane within the LED address region asserts /LATCH. A 74LS14 inverter converts this into the active-high latch-enable signal for the 74LS373. This establishes that the LED interface uses the upper data byte, D8–D15, for its write control.

### Wait-state generator control
This controls the asynchronous clear input of the external 74HCTLS164 shift register.

The register is cleared when any of the following conditions is true.
- All three bus strobes are inactive.
- A read is indicated and neither byte strobe is active.
- None of the LED, RAM, or ROM regions is selected.

The separate read and write conditions establish different timing behavior for those bus cycles. This signal clears the timing register only. It does not reset the CPU or DUART.

### Bus acknowledgment
The GAL asserts /DTACK whenever either of these conditions occurs.
- The third stage of the shift register, Q2, goes high.
- The MC68681 DUART asserts its active-low acknowledgment.

### Final Architecture
![](Pictures/GAL20V8B-Architecture.png)

[I don't remember programming the GAL20V8B, but it has been almost 30 years. There's only a handful of equations, so it's possible my lab partner or I programmed it. It's also equally likely, it was provided.]

## Evidence and remaining questions

Based on the component markings, wiring observations and course recollections, cross-checked against firmware_reconstructed.asm. The addresses describe what the program accesses. Confirming the full address decoding, LED latch connections and external pinout would require tracing the wire-wrap connections and checking the GAL logic.
