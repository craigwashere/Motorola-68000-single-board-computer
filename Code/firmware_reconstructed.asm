;************************************************************************************************
;* Motorola 68000 SINGLE BOARD COMPUTER															*
;************************************************************************************************
; --- Memory-Mapped Hardware Registers (MC68681 DUART at Base $4000) ---
DUART_MRA		EQU		$4001									; Mode Register A (MR1A / MR2A)
DUART_SRA		EQU		$4003									; Status Register A (Read)
DUART_CSRA		EQU		$4003									; Clock Select Register A (Write)
DUART_CRA		EQU		$4005									; Command Register A (Write)
DUART_RBA		EQU		$4007									; Receive Holding Register A (Read)
DUART_TBA		EQU		$4007									; Transmit Holding Register A (Write)
DUART_ACR		EQU		$4009									; Auxiliary Control Register (Write)

; --- RAM Variables ----------------------------------------
CURSOR_MODE		EQU		$20F0									; $FF = LED, $AA = Terminal
CHAR_BUF		EQU		$20F2									; Serial character buffer
CURSOR_STATE	EQU		$20F6									; Current animation pattern
CURSOR_DELAY	EQU		$20F8									; Animation delay multiplier

; --- Memory-Mapped Hardware -------------------------------
LED_OUTPUT		EQU		$8000									; LED bar graph output

; --- Cursor Mode Constants --------------------------------
LED_MODE		EQU		$FF
TERMINAL_MODE	EQU		$AA

;************************************************************************************************
;*											EXCEPTION VECTOR TABLE								*
;* Vector	Address	Original value	Purpose														*
;* 0	$0000	$00002FFE	Initial stack pointer												*
;* 1	$0004	$00000080	Reset handler														*
;* 2	$0008	$00000198	Bus error															*
;* 3	$000C	$000001A2	Address error														*
;* 4	$0010	$000001AC	Illegal instruction													*
;* 5	$0014	$000001B6	Division by zero													*
;* 6	$0018	$000001B6	CHK instruction														*
;* 7	$001C	$000001B6	TRAPV instruction													*
;* 8	$0020	$000001B6	Privilege violation													*
;* 9	$0024	$000001B6	Trace																*
;* 10–31	$0028–$007C	$000001B6	Default exception handler									*
;*																								*
;* Reset handler, bus error, address error, and illegal instruction are already defined by our	*
;* routine labels. The assembler will automatically resolve the forward references in our vector*
;* table.																						*
;************************************************************************************************

INITIAL_SSP		EQU		$00002FFE
;RESET_HANDLER	EQU		$00000080
;BUS_ERROR_HANDLER	EQU	$00000198
;ADDRESS_ERROR_HANDLER	EQU	$000001A2
;ILLEGAL_INSTRUCTION_HANDLER	EQU	$000001AC

	ORG		$00000000
VECTOR_TABLE:
	DC.L	INITIAL_SSP
	DC.L	RESET_HANDLER
	DC.L	BUS_ERROR_HANDLER
	DC.L	ADDRESS_ERROR_HANDLER
	DC.L	ILLEGAL_INSTRUCTION_HANDLER
	DCB.L	27,DEFAULT_EXCEPTION_HANDLER						; generate 27 consecutive 32-bit
																; entries containing the address
																; of DEFAULT_EXCEPTION_HANDLER

;************************************************************************************************
;*											RESET_HANDLER										*
;************************************************************************************************
RESET_HANDLER:
	MOVEA.L		#$2FE0,SP										; INITIALIZE STACK POINTER
	MOVE.B		#$30,(DUART_CRA).W								; RESET TRANSMITTER
	MOVE.B		#$20,(DUART_CRA).W								; RESET RECEIVER
	MOVE.B		#$10,(DUART_CRA).W								; RESET MODE REGISTER POINTER TO MR1A
	MOVE.B		#$13,(DUART_MRA).W								; MR1A: NO PARITY, 8 BITS PER CHARACTER
	MOVE.B		#$7,(DUART_MRA).W								; MR2A: NORMAL MODE; 1 STOP BIT
	MOVE.B		#$BB,(DUART_CSRA).W								; SET BAUD RATE
	MOVE.B		#$5,(DUART_CRA).W								; ENABLE TRANSMITTER AND RECEIVER
	MOVE.B		#$40,(CURSOR_DELAY).W							; INITIALIZE RAM VARIABLES
	MOVE.B		#$FF,(CURSOR_MODE).W
	CLR.L		D0												; CLEAR DATA REGISTERS
	CLR.L		D1
	CLR.L		D2
	CLR.L		D3
	CLR.L		D4
	CLR.L		D5
	CLR.L		D6
	CLR.L		D7
MAIN_MENU:
	BSR.W		DISPLAY_MENU									; DISPLAY MENU
	BSR.W		INITIALIZE_CURSOR								; START CURSOR ANIMATION
CURSOR_LOOP:		
	MOVE.		(CURSOR_DELAY).W,D5								; THIS IS PART DELAY FOR CURSOR ANIMATION
OUTER_DELAY:
	MOVE.W		#$400,D6										; SETUP CURSOR ANIMATION TIMER
INNER_DELAY:
	BSR.W		RX_READY										; CHECK IF CHARACTER TO READ
	BNE.W		PROCESS_COMMAND									; IF CHARACTER AVAILABLE, PROCESS IT
	SUBQ.W		#$1,D6											; ADJUST TIMER AND
	BNE.B		INNER_DELAY										; CHECK AGAIN
	SUBQ.W		#$1,D5
	BNE.B		OUTER_DELAY
	BSR.W		UPDATE_CURSOR									; 'ANIMATE' CURSOR
	BRA.B		CURSOR_LOOP
PROCESS_COMMAND:
	BSR.W		CLEAR_CURSOR									; ERASE CURSOR
	PEA			(MAIN_MENU).W
	BSR.W		READ_CHAR
	BSR.W		WRITE_CHAR
	
;************************************************************************************************
;*											COMMAND PROCESSING									*
;************************************************************************************************
	CLR.L		D0												; Clear command register
	MOVE.B		(CHAR_BUF).W,D0									; Get input character
	CMPI.B		#'7',D0											; Check upper bound
	BCC.W		COMMAND_ERROR									; Reject characters >= '7'
	SUBI.B		#'1',D0											; Convert ASCII to zero-based index
	BCS.W		COMMAND_ERROR									; Reject characters below '1'
	MOVEA.L		#COMMAND_TABLE,A0								; Load dispatch table address
	LSL.L		#2,D0											; Multiply index by 4
	ADDA.L		D0,A0											; Calculate table entry address
	MOVEA.L		(A0),A1											; Retrieve command handler address
	JMP			(A1)											; Execute selected command

COMMAND_ERROR:
	BSR.W		INVALID_COMMAND									; Display error message
	RTS															; Return to main menu

;************************************************************************************************
;*											COMMAND DISPATCH TABLE								*
;************************************************************************************************
COMMAND_TABLE:
	DC.L	CHAR_ECHO											; Command 1 - Character echo
	DC.L	SET_CURSOR_RATE										; Command 2 - Set cursor speed
	DC.L	RAM_TEST											; Command 3 - RAM diagnostics
	DC.L	DEC_MODE											; Command 4 - Decimal display
	DC.L	HEX_MODE											; Command 5 - Hexadecimal display
	DC.L	TOGGLE_CURSOR_MODE									; Command 6 - Toggle LED/terminal

;************************************************************************************************
;*											RX_READY											*
;* RX_READY: Poll Status Register A for incoming data (Bit 0 = RxRDY)							*
;* Returns:  D3.B = 1 if character waiting (Z=0), D3.B = 0 if empty (Z=1)						*
;************************************************************************************************
RX_READY:
	MOVE.B		(DUART_SRA).W,D3
	ANDI.B		#$1,D3
	RTS
;
;************************************************************************************************
;*											TX_READY											*
;* TX_READY: Poll Status Register A for transmit readiness (Bit 2 = TxRDY)						*
;* Returns:  D3.B = 4 if ready to send (Z=0), D3.B = 0 if busy (Z=1)							*
;************************************************************************************************
TX_READY:
	MOVE.B      (DUART_SRA).W,D3
	ANDI.B      #$4,D3
	RTS
;
;************************************************************************************************
;*											READ_CHAR											*
;************************************************************************************************
READ_CHAR:
	bsr.b		RX_READY										; WAIT UNTIL CHAR IS READY
	BEQ.B		READ_CHAR
	MOVE.B		(DUART_RBA).W,(CHAR_BUF).W						; MOVE FROM DUART TO BUFFER
	RTS
;
;************************************************************************************************
;*											WRITE_CHAR											*
;************************************************************************************************
WRITE_CHAR:
	BSR.B		TX_READY										; WAIT UNTIL DUART IS READY
	BEQ.B		WRITE_CHAR
	MOVE.B		(CHAR_BUF).W,(DUART_TBA).W						; MOVE CHAR FROM BUFFER TO DUART
	RTS
;
;************************************************************************************************
;*											PRINT_STRING										*
;* PRINT_STRING: Transmit null-terminated string pointed to by A5								*
;* Input:        A5 = Pointer to null-terminated string											*
;************************************************************************************************
PRINT_STRING:
	MOVE.B		(A5),(CHAR_BUF).W
	TST.B		(CHAR_BUF).W
	BEQ.W		END_PRINT_STRING
	BSR.B		WRITE_CHAR
	ADDQ.L		#$1,A5
	BRA.B		PRINT_STRING
END_PRINT_STRING:
	RTS

;************************************************************************************************
;*											DISPLAY_MENU										*
;************************************************************************************************
DISPLAY_MENU:
	MOVEA.L		#WELCOME_MSG,A5								
	BSR.B		PRINT_STRING								
	RTS

;************************************************************************************************
;*											INVALID_COMMAND										*
;************************************************************************************************
INVALID_COMMAND:
	MOVEA.L		#INV_COMM_MSG,A5
	BSR.B		PRINT_STRING
	RTS

;************************************************************************************************
;*											BUS_ERROR_HANDLER									*
;************************************************************************************************
BUS_ERROR_HANDLER:
	MOVEA.L		#BUS_ERR_MSG,A5
	BSR.B		PRINT_STRING
	RESET
;
;************************************************************************************************
;*											ADDRESS_ERROR_HANDLER								*
;************************************************************************************************
ADDRESS_ERROR_HANDLER:
	MOVEA.L		#ADDR_ERR_MSG,A5
	BSR.B		PRINT_STRING
	RESET

;************************************************************************************************
;*											ILLEGAL_INSTRUCTION_HANDLER							*
;************************************************************************************************
ILLEGAL_INSTRUCTION_HANDLER:
	MOVEA.L		#ILL_INST_MSG,A5
	BSR.B		PRINT_STRING
	RTE

;************************************************************************************************
;*											DEFAULT_EXCEPTION_HANDLER							*
;************************************************************************************************
DEFAULT_EXCEPTION_HANDLER:
	MOVEA.L		#DEF_EXC_MSG,A5
	BSR.B		PRINT_STRING
	RTE

;************************************************************************************************
;*											RAM_TEST_FAILURE									*
;************************************************************************************************
RAM_TEST_FAILURE:
	MOVEA.L		#RAM_ERROR_MSG,A5
	BSR.B		PRINT_STRING
	RESET														; I GUESS WE RESET THE COMPUTER
																; IF RAM TEST FAILS?

;************************************************************************************************
;*											SOME STRINGS										*
;************************************************************************************************
WELCOME_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"THREE STOOGES COMPUTER COMPANY PRESENTS:"
	DC.B		$0D,$0A
	DC.B		"MOTOROLA 68000 PIECE-O-SHIT COMMAND PROCESSOR"
	DC.B		$0D,$0A

MENU:
	DC.B		"CURRENT ACTIVE VIBRATOR SETTINGS:"
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"    1. MAKE ME SAY WHAT YOU WANT TO HEAR (ESC TO BE ALONE)"
	DC.B		$0D,$0A
	DC.B		"    2. SET CURSOR AROUSAL RATE"
	DC.B		$0D,$0A
	DC.B		"    3. NON-DESTRUCTIVE HYMAN (CHERRY) TEST"
	DC.B		$0D,$0A
	DC.B		"    4. I LOVE THE WAY YOU PUSH MY BUTTONS (ESC TO LET ME FINISH)"
	DC.B		$0D,$0A
	DC.B		"    5. HEX ME,BABY.  HEX ME!!! (ESC TO PULL OUT)"
	DC.B		$0D,$0A
	DC.B		"    6. BLONDE OR BRUNETTE"
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"ENTER COMMAND> "
	DC.B		$00

;INVALID COMMAND MESSAGE
INV_COMM_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"I DON'T KNOW YOU WELL ENOUGH TO LET YOU PUSH THAT BUTTON"
	DC.B		$0D,$0A,$00

;BUS ERROR MESSAGE
BUS_ERR_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"STAY AWAY FROM MY BACK DOOR"
	DC.B		$0D,$0A,$00

;ADDRESS ERROR MESSAGE
ADDR_ERR_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"MY NAME ISN'T DONNA, YOU BASTARD!!"
	DC.B		$0D,$0A,$00

;ILLEGAL INSTRUCTION MESSAGE
ILL_INST_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"THAT'S NOT LEGAL IN THIS STATE"
	DC.B		$0D,$0A,$00

;DEFAULT EXCEPTION MESSAGE
DEF_EXC_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"EVEN I WON'T DO YOU!!!"
	DC.B		$0D,$0A,$00

RAM_ERROR_MSG:
	DC.B		$0D,$0A,$0D,$0A
	DC.B		"DON'T YOU LIKED TO BE TOUCHED THERE??"
	DC.B		$0D,$0A,$00,$00

;************************************************************************************************
;*											INITIALIZE CURSOR									*
;************************************************************************************************
INITIALIZE_CURSOR:
	CMPI.B		#LED_MODE,(CURSOR_MODE).W						; ARE WE IN LED MODE?
	BNE.W		WRITE_CURSOR									; IF NOT, DRAW CURSOR
	MOVE.B		#$FE,(CURSOR_STATE).W							
	MOVE.B		(CURSOR_STATE).W,(LED_OUTPUT).L
	RTS
WRITE_CURSOR:
	MOVE.B		#$7C,(CHAR_BUF).W
	MOVE.B		#$7C,(CURSOR_STATE).W
	BSR.W		WRITE_CHAR
	RTS

;************************************************************************************************
;*											CLEAR CURSOR										*
;************************************************************************************************
CLEAR_CURSOR:
	CMPI.B		#LED_MODE,(CURSOR_MODE).W						; ARE WE IN LED MODE?
	BNE.W		WRITE_BACKSPACE									; IF NOT, ERASE CURSOR FROM SCEEN
	MOVE.B		#LED_MODE,(LED_OUTPUT).L						; STORE WHERE WE WERE?
	RTS
WRITE_BACKSPACE:
	MOVE.B		#$8,(CHAR_BUF).W								; WRITE BACKSPACE TO DUART TO 
	BSR.W		WRITE_CHAR										; ERASE CURSOR FROM SCREEN
	RTS

;************************************************************************************************
;*											UPDATE CURSOR										*
;************************************************************************************************
UPDATE_CURSOR:
	CMPI.B		#LED_MODE,(CURSOR_MODE).W						; ARE WE IN LED MODE?
	BNE.W		DRAW_CURSOR										; IF NOT UPDATE 'ANIMATION'
	CMPI.B		#$0,(CURSOR_STATE).W
	BEQ.B		INITIALIZE_CURSOR
	MOVE.B		(CURSOR_STATE).W,D4
	ASL.B		#$1,D4
	MOVE.B		D4,(CURSOR_STATE).W
	MOVE.B		(CURSOR_STATE).W,(LED_OUTPUT).L
	RTS
DRAW_CURSOR:
	MOVE.B		#$8,(CHAR_BUF).W
	MOVE.B		(CURSOR_STATE).W,D4
	CMPI.B		#$7C,D4											; COMPARE CURRENT STATE TO '|'
	BNE.W		CHECK_FOR_FWD_SLASH								; IF NOT '|', CHECK FOR '/'
	MOVE.B		#$2F,(CURSOR_STATE).W							; IF '|', SET TO '/' AND OUTPUT
	BRA.W		OUTPUT_CURSOR
CHECK_FOR_FWD_SLASH:
	CMPI.B		#$2F,D4											; COMPARE CURRENT STATE TO '/'
	BNE.W		CHECK_FOR_DASH									; IF NOT '/', CHECK FOR '-'
	MOVE.B		#$2D,(CURSOR_STATE).W							; IF '/', SET TO '-' AND OUTPUT
	BRA.W		OUTPUT_CURSOR
CHECK_FOR_DASH:
	CMPI.B		#$2D,D4											; COMPARE CURSOR STATE TO '-'
	BNE.W		SET_TO_PIPE										; IF NOT '-', CHECK FOR '\'
	MOVE.B		#$5C,(CURSOR_STATE).W							; IF '-', SET TO '\' AND OUTPUT
	BRA.W		OUTPUT_CURSOR
SET_TO_PIPE:
	MOVE.B		#$7C,(CURSOR_STATE).W							; ELSE, STATE TO '|' AND OUTPUT
OUTPUT_CURSOR:
	BSR.W		WRITE_CHAR										; WRITE BACKSPACE
	MOVE.B		(CURSOR_STATE).W,(CHAR_BUF).W					; WRITE NEW CURSOR
	BSR.W		WRITE_CHAR
	RTS

;************************************************************************************************
;*											CHAR_ECHO											*
;************************************************************************************************
CHAR_ECHO:
	MOVEA.L		#PROMPT1,A5										; WRITE OUR PROMPT TO THE SCREEN
	BSR.W		PRINT_STRING
CHAR_ECHO_LOOP:
	BSR.W		READ_CHAR										; READ CHAR BACK
	CMPI.B		#$1B,(CHAR_BUF).W								; CHECK FOR ESC PRESS
	BEQ.W		END_CHAR_ECHO									; EXIT IF SO
	BSR.W		WRITE_CHAR										; IF NOT, WRITE IT BACK
	BRA.B		CHAR_ECHO_LOOP									; LOOP UNTIL ESC
END_CHAR_ECHO:
	RTS
PROMPT1:
	DC.B		$0D,$0A
	DC.B		"WHAT CAN I SAY TO PLEASE YOU?? (ESC TO EXIT)"
	DC.B		$0D,$0A,$00,$00

;************************************************************************************************
;*											SET_CURSOR_RATE										*
;* IF WE READ IN RAW INTERGER VALUES, WE STRIP OFF THE LOW NYBBLE, APPLY A MULTIPLIER(x16) FOR A*
;* DECENT DIFFERENCE IN APPEARANCE.																*
;*																								*
;* LOOKS LIKE WE DIDN'T DO ANY ERROR CHECKING ON THE INPUT...									*
;************************************************************************************************
SET_CURSOR_RATE:
	MOVEA.L		#PROMPT2,A5										; WRITE OUR PROMPT
	BSR.W		PRINT_STRING
	BSR.W		READ_CHAR										; READ INPUT
	BSR.W		WRITE_CHAR										; WRITE IT BACK TO SCREEN
	MOVE.B		(CHAR_BUF).W,D4
	ANDI.B		#$F,D4											; TAKE LOW NYBBLE
	LSL.B		#$4,D4											; ADD MULTIPLIER
	MOVE.B		D4,(CURSOR_DELAY).W								; UPDATE DELAY MEMORY
	RTS
PROMPT2:
	DC.B		$0D,$0A
	DC.B		"HOW FAST DO YOU WANT TO GET HARD?(1-9) "
	DC.B		$00

;************************************************************************************************
;*											RAM_TEST											*
;************************************************************************************************
RAM_TEST:
	MOVEA.W		#$2FFF,A0										;ADDR TO START CHECKING
	MOVE.B		#$55,D0											; BYTE TO WRITE TO EVERY RAM ADDR
	MOVEA.L		#PROMPT3,A5										; WRITE OUR PROMPT
	BSR.W		PRINT_STRING
RAM_TEST_LOOP:
	MOVE.B		(A0),D2											; SAVE BYTE SO WE DON'T CLOBBER IT
	MOVE.B		D0,(A0)											; WRITE TEST BYTE TO RAM
	MOVE.B		(A0),D1											; READ TEST BYTE FROM RAM
	CMP.W		D0,D1											; ARE THEY THE SAME?
	BNE.W		RAM_TEST_FAILURE								; IF NOT GOTO FAULT
	MOVE.B		D2,(A0)											; RESTORE SAVED BYTE
	SUBQ.W		#$1,A0											; MOVE TO NEXT RAM ADDRESS
	CMPA.W		#$1FFF,A0										; ARE WE AT BOTTOM OF RAM?
	BNE.B		RAM_TEST_LOOP									; IF NOT, DO SOME MORE
	RTS
PROMPT3:
	DC.B		$0D,$0A
	DC.B		"TESTING EVERY PART OF YOUR BODY "
	DC.B		$00,$00
;
;************************************************************************************************
;*											DECIMAL MODE										*
;************************************************************************************************
DEC_MODE:
	MOVEA.L		#PROMPT4,A5										; WRITE OUR PROMPT
	BSR.W		PRINT_STRING
DEC_MODE_LOOP:
	BSR.W		READ_CHAR										
	BSR.W		WRITE_CHAR
	MOVE.B		(CHAR_BUF).W,D7
	CMPI.B		#$1B,(CHAR_BUF).W								; CHECK FOR ESC
	BEQ.W		END_DEC_MODE									; IF PRESSED RETURN TO MAIN MENU
	MOVE.B		#$20,(CHAR_BUF).W
	BSR.W		WRITE_CHAR
	DIVU.W		#$64,D7
	BSR.W		PRINT_DECIMAL_DIGIT
	DIVU.W		#$A,D7
	BSR.W		PRINT_DECIMAL_DIGIT
	ADDI.B		#$30,D7
	MOVE.B		D7,(CHAR_BUF).W
	BSR.W		WRITE_CHAR
	MOVE.B		#$20,(CHAR_BUF).W
	BSR.W		WRITE_CHAR
	BSR.B		DEC_MODE_LOOP
END_DEC_MODE:
	RTS

;************************************************************************************************
;* 											PRINT_DECIMAL_DIGIT									*
;************************************************************************************************
PRINT_DECIMAL_DIGIT:
	MOVE.B		D7,D6
	ANDI.L		#$FFFF0000,D7									; GET HIGH 2 BYTES
	ROR.L		#$8,D7											; WE HAVE TO SHIFT TWICE BECAUSE
	ROR.L		#$8,D7											; THE MAX WE CAN DO ONCE IS 8
	ADDI.B		#$30,D6											; ADD '0'
	MOVE.B		D6,(CHAR_BUF).W
	BSR.W		WRITE_CHAR
	RTS
PROMPT4:
	DC.B		$0D,$0A
	DC.B		"PUSH MY BUTTONS, HONEY.  I'LL SAY YES IN DECIMAL. "
	DC.B		$00,$00

;************************************************************************************************
;*											HEX MODE											*
;************************************************************************************************
HEX_MODE:
	MOVEA.L		#PROMPT5,A5										; WRITE OUR PROMPT
	BSR.W		PRINT_STRING
HEX_MODE_LOOP:
	BSR.W		READ_CHAR
	BSR.W		WRITE_CHAR
	MOVE.B		(CHAR_BUF).W,D7									; PUT THE READ CHAR IN TWO REGISTERS
	MOVE.B		(CHAR_BUF).W,D6									; SO WE CAN DEAL WITH EACH NYBBLE
	CMPI.B		#$1B,(CHAR_BUF).W								; CHECK FOR ESC
	BEQ.W		END_HEX_MODE
	MOVE.B		#$20,(CHAR_BUF).W								; WRITE A SPACE BACK
	BSR.W		WRITE_CHAR
	ANDI.B		#$F0,D7											; PUT HIGH NYBBLE IN D7
	ANDI.B		#$F,D6											; PUT LOW NYBBLE IN D6
	ROR.B		#$4,D7											; SHIFT D7 OVER 4
	BSR.W		PRINT_HEX_DIGIT									; PRINT WHAT'S IN D7
	MOVE.B		D6,D7											; MOVE D6 TO D7
	BSR.W		PRINT_HEX_DIGIT									; PRINT WHAT'S IN D7
	MOVE.B		#$20,(CHAR_BUF).W								; PRINT A SPACE
	BSR.W		WRITE_CHAR
	BSR.B		HEX_MODE_LOOP									; DO IT AGAIN
END_HEX_MODE:
	RTS
;************************************************************************************************
;*											PRINT HEX DIGIT										*
;************************************************************************************************
PRINT_HEX_DIGIT:
	CMPI.B		#$9,D7											; IS DIGIT GREATER THAN '9'
	BGT.W		HEX_LETTER										; IF SO, ADJUST IT
	ADDI.B		#$30,D7											; ADD '0'
	BRA.W		OUTPUT_HEX_DIGIT
HEX_LETTER:
	ADDI.B		#$37,D7											; ADD 55 TO PUT IT IN A-F RANGE
OUTPUT_HEX_DIGIT:
	MOVE.B		D7,(CHAR_BUF).W
	BSR.W		WRITE_CHAR
	RTS
PROMPT5:
	DC.B		$0D,$0A
	DC.B		"I LIKE HEX HOT AND WET "
	DC.B		$00

;************************************************************************************************
;*											TOGGLE CURSOR MODE									*
;************************************************************************************************
TOGGLE_CURSOR_MODE:
	BSR.W		CLEAR_CURSOR									; CLEAR CURSOR FOR EITHER MODE
	CMPI.B		#LED_MODE,(CURSOR_MODE).W						; ARE WE IN LED MODE?
	BNE.W		SET_LED_MODE									; GOTO SET LED_MODE
	MOVE.B		#TERMINAL_MODE,(CURSOR_MODE).W					; SET TO SPINNING CURSOR
	BRA.W		RESTART_CURSOR

SET_LED_MODE:
	MOVE.B		#LED_MODE,(CURSOR_MODE).W						; SET TO LED MODE

RESTART_CURSOR:
	BSR.W		INITIALIZE_CURSOR
	RTS
	
;************************************************************************************************
	DCB.B 2190,0												; THESE ARE HERE TO PAD
	DCB.B 4096,255												; THE REST OF THE .BIN FILE
	END
