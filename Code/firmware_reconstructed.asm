;************************************************************************************************
;* Motorola 68000 Serial I/O Driver for MC68681 DUART (Channel A)				*
;************************************************************************************************
; --- Memory-Mapped Hardware Registers (MC68681 DUART at Base $4000) ---

DUART_MRA       EQU     $4001           ; Mode Register A (MR1A / MR2A)

DUART_SRA       EQU     $4003           ; Status Register A (Read)

DUART_CSRA      EQU     $4003           ; Clock Select Register A (Write)

DUART_CRA       EQU     $4005           ; Command Register A (Write)

DUART_RBA       EQU     $4007           ; Receive Holding Register A (Read)

DUART_TBA       EQU     $4007           ; Transmit Holding Register A (Write)

DUART_ACR       EQU     $4009           ; Auxiliary Control Register (Write)

; --- RAM Variables ----------------------------------------


CURSOR_MODE     EQU     $20F0   	; $FF = LED, $AA = Terminal

CHAR_BUF        EQU     $20F2   	; Serial character buffer

CURSOR_STATE    EQU     $20F6   	; Current animation pattern

CURSOR_DELAY    EQU     $20F8   	; Animation delay multiplier



; --- Memory-Mapped Hardware -------------------------------


LED_OUTPUT      EQU     $8000   	; LED bar graph output



; --- Cursor Mode Constants --------------------------------


LED_MODE        EQU     $FF

TERMINAL_MODE   EQU     $AA

;************************************************************************************************
;*                                           EXCEPTION VECTOR TABLE				*
;* Vector	Address	Original value	Purpose							*
;* 0	$0000	$00002FFE	Initial stack pointer						*
;* 1	$0004	$00000080	Reset handler							*
;* 2	$0008	$00000198	Bus error							*
;* 3	$000C	$000001A2	Address error							*
;* 4	$0010	$000001AC	Illegal instruction						*
;* 5	$0014	$000001B6	Division by zero						*
;* 6	$0018	$000001B6	CHK instruction							*
;* 7	$001C	$000001B6	TRAPV instruction						*
;* 8	$0020	$000001B6	Privilege violation						*
;* 9	$0024	$000001B6	Trace								*
;* 10–31	$0028–$007C	$000001B6	Default exception handler			*
;*												*
;* Reset handler, bus error, address error, and illegal instruction are already defined by our	*
;* routine labels. The assembler will automatically resolve the forward references in our vector*
;* table.											*
;************************************************************************************************

INITIAL_SSP     		EQU     $00002FFE
;RESET_HANDLER			EQU	$00000080
;BUS_ERROR_HANDLER		EQU	$00000198
;ADDRESS_ERROR_HANDLER		EQU	$000001A2
;ILLEGAL_INSTRUCTION_HANDLER	EQU	$000001AC

                ORG     $00000000
VECTOR_TABLE:

			DC.L    INITIAL_SSP
			DC.L    RESET_HANDLER

			DC.L    BUS_ERROR_HANDLER
			DC.L    ADDRESS_ERROR_HANDLER
			DC.L    ILLEGAL_INSTRUCTION_HANDLER
			DCB.L   27,DEFAULT_EXCEPTION_HANDLER		; generate 27 consecutive 32-bit
									; entries containing the address
									; of DEFAULT_EXCEPTION_HANDLER

;************************************************************************************************
;*                                           RESET_HANDLER                                      *
;************************************************************************************************
RESET_HANDLER:		movea.l     #$2fe0,SP				; INITIALIZE STACK POINTER
			move.b      #$30,(DUART_CRA).W                  	; RESET TRANSMITTER
			move.b      #$20,(DUART_CRA).W                  	; RESET RECEIVER
			move.b      #$10,(DUART_CRA).W                  	; RESET MODE REGISTER POINTER TO MR1A
			move.b      #$13,(DUART_MRA).W                  	; MR1A: NO PARITY, 8 BITS PER CHARACTER
			move.b      #$7,(DUART_MRA).W                   	; MR2A: NORMAL MODE; 1 STOP BIT
			move.b      #$BB,(DUART_CSRA).W                 	; Set baud rate
			move.b      #$5,(DUART_CRA).W			; enable transmitter and receiver
			move.b      #$40,(CURSOR_DELAY).W			; Initialize RAM variables
			move.b      #$FF,(CURSOR_MODE).W
			clr.l       D0					; Clear data registers
			clr.l       D1
			clr.l       D2
			clr.l       D3
			clr.l       D4
			clr.l       D5
			clr.l       D6
			clr.l       D7
MAIN_MENU:		bsr.w       DISPLAY_MENU			; DISPLAY MENU
			bsr.w       INITIALIZE_CURSOR			; START CURSOR ANIMATION
CURSOR_LOOP:		move.b      (CURSOR_DELAY).W,D5
OUTER_DELAY:		move.w      #$400,D6
INNER_DELAY:		bsr.w       RX_READY
			bne.w       PROCESS_COMMAND
			subq.w      #$1,D6
			bne.b       INNER_DELAY
			subq.w      #$1,D5
			bne.b       OUTER_DELAY
			bsr.w       UPDATE_CURSOR
			bra.b       CURSOR_LOOP
PROCESS_COMMAND:	bsr.w       CLEAR_CURSOR
			pea         (MAIN_MENU).W
			bsr.w       READ_CHAR
			bsr.w       WRITE_CHAR
;************************************************************************************************
;*                                           COMMAND PROCESSING                                  *
;************************************************************************************************
			CLR.L   D0					; Clear command register
			MOVE.B  (CHAR_BUF).W,D0				; Get input character
			CMPI.B  #'7',D0					; Check upper bound

			BCC.W   COMMAND_ERROR				; Reject characters >= '7'
			SUBI.B  #'1',D0					; Convert ASCII to zero-based index
			BCS.W   COMMAND_ERROR				; Reject characters below '1'


			MOVEA.L #COMMAND_TABLE,A0			; Load dispatch table address
			LSL.L   #2,D0					; Multiply index by 4

			ADDA.L  D0,A0					; Calculate table entry address
			MOVEA.L (A0),A1					; Retrieve command handler address
			JMP     (A1)					; Execute selected command

COMMAND_ERROR:
			BSR.W   INVALID_COMMAND				; Display error message

			RTS						; Return to main menu



;************************************************************************************************
;*                                           COMMAND DISPATCH TABLE                             *
;************************************************************************************************
COMMAND_TABLE:

			DC.L    CHAR_ECHO

			DC.L    SET_CURSOR_RATE

			DC.L    RAM_TEST

			DC.L    DEC_MODE

			DC.L    HEX_MODE

			DC.L    TOGGLE_CURSOR_MODE

;************************************************************************************************
;*                                           RX_READY                                           *
;* RX_READY: Poll Status Register A for incoming data (Bit 0 = RxRDY)				*
;* Returns:  D3.B = 1 if character waiting (Z=0), D3.B = 0 if empty (Z=1)			*
;************************************************************************************************
RX_READY:		move.b      (DUART_SRA).W,D3
			andi.b      #$1,D3
			rts
;
;************************************************************************************************
;*                                           TX_READY                                           *
;* TX_READY: Poll Status Register A for transmit readiness (Bit 2 = TxRDY)			*
;* Returns:  D3.B = 4 if ready to send (Z=0), D3.B = 0 if busy (Z=1)				*
;************************************************************************************************
TX_READY:		move.b      (DUART_SRA).W,D3
			andi.b      #$4,D3
			rts
;
;************************************************************************************************
;*                                           READ_CHAR                                          *
;************************************************************************************************
READ_CHAR:		bsr.b       RX_READY
			beq.b       READ_CHAR
			move.b      (DUART_RBA).W,(CHAR_BUF).W
			rts
;
;************************************************************************************************
;*                                           WRITE_CHAR                                         *
;************************************************************************************************
WRITE_CHAR:		bsr.b       TX_READY
			beq.b       WRITE_CHAR
			move.b      (CHAR_BUF).W,(DUART_TBA).W
			rts
;
;************************************************************************************************
;*                                           PRINT_STRING                                       *
;* PRINT_STRING: Transmit null-terminated string pointed to by A5				*
;* Input:        A5 = Pointer to null-terminated string						*
;************************************************************************************************
PRINT_STRING:		move.b      (A5),(CHAR_BUF).W
			tst.b       (CHAR_BUF).W
			beq.w       END_PRINT_STRING
			bsr.b       WRITE_CHAR
			addq.l      #$1,A5
			bra.b       PRINT_STRING
END_PRINT_STRING:	rts
;
;************************************************************************************************
;*                                           DISPLAY_MENU                                       *
;************************************************************************************************
DISPLAY_MENU:		movea.l     #WELCOME_MSG,A5
			bsr.b       PRINT_STRING
			rts
;
;************************************************************************************************
;*                                           INVALID_COMMAND                                    *
;************************************************************************************************
INVALID_COMMAND:	movea.l     #INV_COMM_MSG,A5
			bsr.b       PRINT_STRING
			rts
;
;************************************************************************************************
;*                                           BUS_ERROR_HANDLER                                  *
;************************************************************************************************
BUS_ERROR_HANDLER:	movea.l     #BUS_ERR_MSG,A5
			bsr.b       PRINT_STRING
			reset
;
;************************************************************************************************
;*                                           ADDRESS_ERROR_HANDLER                              *
;************************************************************************************************
ADDRESS_ERROR_HANDLER:	movea.l     #ADDR_ERR_MSG,A5
			bsr.b       PRINT_STRING
			reset
;
;************************************************************************************************
;*                                           ILLEGAL_INSTRUCTION_HANDLER                        *
;************************************************************************************************
ILLEGAL_INSTRUCTION_HANDLER:	movea.l     #ILL_INST_MSG,A5
				bsr.b       PRINT_STRING
				rte
;
;************************************************************************************************
;*                                           DEFAULT_EXCEPTION_HANDLER                          *
;************************************************************************************************
DEFAULT_EXCEPTION_HANDLER:	movea.l     #DEF_EXC_MSG,A5
				bsr.b       PRINT_STRING
				rte
;
;************************************************************************************************
;*                                           RAM_TEST_FAILURE                                   *
;************************************************************************************************
RAM_TEST_FAILURE:	movea.l     #RAM_ERROR_MSG,A5
			bsr.b       PRINT_STRING
			RESET						; I GUESS WE RESET THE COMPUTER
									; IF RAM TEST FAILS?

;************************************************************************************************
;*                                           SOME STRINGS                                       *
;************************************************************************************************
WELCOME_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "THREE STOOGES COMPUTER COMPANY PRESENTS:"
                DC.B    $0D,$0A
                DC.B    "MOTOROLA 68000 PIECE-O-SHIT COMMAND PROCESSOR"
                DC.B    $0D,$0A

MENU:
                DC.B    "CURRENT ACTIVE VIBRATOR SETTINGS:"
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "    1. MAKE ME SAY WHAT YOU WANT TO HEAR (ESC TO BE ALONE)"
                DC.B    $0D,$0A
                DC.B    "    2. SET CURSOR AROUSAL RATE"
                DC.B    $0D,$0A
                DC.B    "    3. NON-DESTRUCTIVE HYMAN (CHERRY) TEST"
                DC.B    $0D,$0A
                DC.B    "    4. I LOVE THE WAY YOU PUSH MY BUTTONS (ESC TO LET ME FINISH)"
                DC.B    $0D,$0A
                DC.B    "    5. HEX ME,BABY.  HEX ME!!! (ESC TO PULL OUT)"
                DC.B    $0D,$0A
                DC.B    "    6. BLONDE OR BRUNETTE"
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "ENTER COMMAND> "
                DC.B    $00








;INVALID COMMAND MESSAGE
INV_COMM_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "I DON'T KNOW YOU WELL ENOUGH TO LET YOU PUSH THAT BUTTON"
                DC.B    $0D,$0A,$00

;BUS ERROR MESSAGE
BUS_ERR_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "STAY AWAY FROM MY BACK DOOR"
                DC.B    $0D,$0A,$00

;ADDRESS ERROR MESSAGE
ADDR_ERR_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "MY NAME ISN'T DONNA, YOU BASTARD!!"
                DC.B    $0D,$0A,$00

;ILLEGAL INSTRUCTION MESSAGE
ILL_INST_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "THAT'S NOT LEGAL IN THIS STATE"
                DC.B    $0D,$0A,$00

;DEFAULT EXCEPTION MESSAGE
DEF_EXC_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "EVEN I WON'T DO YOU!!!"
                DC.B    $0D,$0A,$00

RAM_ERROR_MSG:
                DC.B    $0D,$0A,$0D,$0A
                DC.B    "DON'T YOU LIKED TO BE TOUCHED THERE??"
                DC.B    $0D,$0A,$00,$00

;************************************************************************************************
;*                                           INITIALIZE CURSOR					*
;************************************************************************************************
INITIALIZE_CURSOR:	cmpi.b      #LED_MODE,(CURSOR_MODE).W
			bne.w       WRITE_CURSOR
			move.b      #$FE,(CURSOR_STATE).W
			move.b      (CURSOR_STATE).W,(LED_OUTPUT).L
			rts
WRITE_CURSOR:		move.b      #$7c,(CHAR_BUF).W
			move.b      #$7c,(CURSOR_STATE).W
			bsr.w       WRITE_CHAR
			rts

;************************************************************************************************
;*                                           CLEAR CURSOR					*
;************************************************************************************************
CLEAR_CURSOR:		cmpi.b      #LED_MODE,(CURSOR_MODE).W
			bne.w       WRITE_BACKSPACE
			move.b      #LED_MODE,(LED_OUTPUT).L
			rts
WRITE_BACKSPACE:	move.b      #$8,(CHAR_BUF).W			; $8 IS BACKSPACE
			bsr.w       WRITE_CHAR
			rts

;************************************************************************************************
;*                                           UPDATE CURSOR					*
;************************************************************************************************
UPDATE_CURSOR:		cmpi.b      #LED_MODE,(CURSOR_MODE).W
			bne.w       DRAW_CURSOR
			cmpi.b      #$0,(CURSOR_STATE).W
			beq.b       INITIALIZE_CURSOR
			move.b      (CURSOR_STATE).W,D4
			asl.b       #$1,D4
			move.b      D4,(CURSOR_STATE).W
			move.b      (CURSOR_STATE).W,(LED_OUTPUT).L
			rts
DRAW_CURSOR:		move.b      #$8,(CHAR_BUF).W
			move.b      (CURSOR_STATE).W,D4
			cmpi.b      #$7c,D4				; COMPARE CURRENT STATE TO '|'
			bne.w       CHECK_FOR_FWD_SLASH			; IF NOT '|', CHECK FOR '/'
			move.b      #$2f,(CURSOR_STATE).W			; IF '|', SET TO '/' AND OUTPUT
			bra.w       OUTPUT_CURSOR
CHECK_FOR_FWD_SLASH:	cmpi.b      #$2f,D4				; COMPARE CURRENT STATE TO '/'
			bne.w       CHECK_FOR_DASH			; IF NOT '/', CHECK FOR '-'
			move.b      #$2d,(CURSOR_STATE).W			; IF '/', SET TO '-' AND OUTPUT
			bra.w       OUTPUT_CURSOR
CHECK_FOR_DASH:		cmpi.b      #$2d,D4				; COMPARE CURSOR STATE TO '-'
			bne.w       SET_TO_PIPE				; IF NOT '-', CHECK FOR '\'
			move.b      #$5c,(CURSOR_STATE).W			; IF '-', SET TO '\' AND OUTPUT
			bra.w       OUTPUT_CURSOR
SET_TO_PIPE:		move.b      #$7c,(CURSOR_STATE).W			; ELSE, STATE TO '|' AND OUTPUT
OUTPUT_CURSOR:		bsr.w       WRITE_CHAR				; WRITE BACKSPACE
			move.b      (CURSOR_STATE).W,(CHAR_BUF).W		; WRITE NEW CURSOR
			bsr.w       WRITE_CHAR
			rts

;************************************************************************************************
;*                                           CHAR_ECHO                                          *
;************************************************************************************************
CHAR_ECHO:		movea.l     #PROMPT1,A5
			bsr.w       PRINT_STRING
CHAR_ECHO_LOOP:		bsr.w       READ_CHAR
			cmpi.b      #$1b,(CHAR_BUF).W
			beq.w       END_CHAR_ECHO
			bsr.w       WRITE_CHAR
			bra.b       CHAR_ECHO_LOOP
END_CHAR_ECHO:		rts
PROMPT1:
                DC.B    $0D,$0A
                DC.B    "WHAT CAN I SAY TO PLEASE YOU?? (ESC TO EXIT)"
                DC.B    $0D,$0A,$00,$00

;************************************************************************************************
;*                                           SET_CURSOR_RATE                                    *
;************************************************************************************************
SET_CURSOR_RATE:	movea.l     #PROMPT2,A5
			bsr.w       PRINT_STRING
			bsr.w       READ_CHAR
			bsr.w       WRITE_CHAR
			move.b      (CHAR_BUF).W,D4
			andi.b      #$f,D4
			lsl.b       #$4,D4
			move.b      D4,(CURSOR_DELAY).W
			rts
PROMPT2:
                DC.B    $0D,$0A
                DC.B    "HOW FAST DO YOU WANT TO GET HARD?(1-9) "
                DC.B    $00

;************************************************************************************************
;*                                           RAM_TEST                                           *
;************************************************************************************************
RAM_TEST:		movea.w     #$2fff,A0
			move.b      #$55,D0
			movea.l     #PROMPT3,A5
			bsr.w       PRINT_STRING
RAM_TEST_LOOP:		move.b      (A0),D2
			move.b      D0,(A0)
			move.b      (A0),D1
			cmp.w       D0,D1
			bne.w       RAM_TEST_FAILURE
			move.b      D2,(A0)
			subq.w      #$1,A0
			cmpa.w      #$1fff,A0
			bne.b       RAM_TEST_LOOP
			rts
PROMPT3:
                DC.B    $0D,$0A
                DC.B    "TESTING EVERY PART OF YOUR BODY "
                DC.B    $00,$00
;
;************************************************************************************************
;*                                           DECIMAL MODE					*
;************************************************************************************************
DEC_MODE:		movea.l     #PROMPT4,A5
			bsr.w       PRINT_STRING
DEC_MODE_LOOP:		bsr.w       READ_CHAR
			bsr.w       WRITE_CHAR
			move.b      (CHAR_BUF).W,D7
			cmpi.b      #$1b,(CHAR_BUF).W
			beq.w       END_DEC_MODE
			move.b      #$20,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			divu.w      #$64,D7
			bsr.w       PRINT_DECIMAL_DIGIT
			divu.w      #$a,D7
			bsr.w       PRINT_DECIMAL_DIGIT
			addi.b      #$30,D7
			move.b      D7,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			move.b      #$20,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			bsr.b       DEC_MODE_LOOP
END_DEC_MODE:		rts


;************************************************************************************************
;*                                           PRINT_DECIMAL_DIGIT                                     *
;************************************************************************************************
PRINT_DECIMAL_DIGIT:	move.b      D7,D6
			andi.l      #$FFFF0000,D7
			ror.l       #$8,D7
			ror.l       #$8,D7
			addi.b      #$30,D6
			move.b      D6,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			rts
PROMPT4:
                DC.B    $0D,$0A
                DC.B    "PUSH MY BUTTONS, HONEY.  I'LL SAY YES IN DECIMAL. "
                DC.B    $00,$00


;************************************************************************************************
;*                                           HEX MODE						*
;************************************************************************************************
HEX_MODE:		movea.l     #PROMPT5,A5
			bsr.w       PRINT_STRING
HEX_MODE_LOOP:		bsr.w       READ_CHAR
			bsr.w       WRITE_CHAR
			move.b      (CHAR_BUF).W,D7
			move.b      (CHAR_BUF).W,D6
			cmpi.b      #$1b,(CHAR_BUF).W
			beq.w       END_HEX_MODE
			move.b      #$20,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			andi.b      #$F0,D7
			andi.b      #$f,D6
			ror.b       #$4,D7
			bsr.w       PRINT_HEX_DIGIT
			move.b      D6,D7
			bsr.w       PRINT_HEX_DIGIT
			move.b      #$20,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			bsr.b       HEX_MODE_LOOP
END_HEX_MODE:		rts
;************************************************************************************************
;*                                           PRINT HEX DIGIT					*
;************************************************************************************************
PRINT_HEX_DIGIT:	cmpi.b      #$9,D7
			bgt.w       HEX_LETTER
			addi.b      #$30,D7
			bra.w       OUTPUT_HEX_DIGIT
HEX_LETTER:		addi.b      #$37,D7
OUTPUT_HEX_DIGIT:	move.b      D7,(CHAR_BUF).W
			bsr.w       WRITE_CHAR
			rts
PROMPT5:
                DC.B    $0D,$0A
                DC.B    "I LIKE HEX HOT AND WET "
                DC.B    $00


;************************************************************************************************
;*                                           TOGGLE CURSOR MODE					*
;************************************************************************************************
TOGGLE_CURSOR_MODE:	BSR.W       CLEAR_CURSOR

		CMPI.B      #LED_MODE,(CURSOR_MODE).W

			BNE.W       SET_LED_MODE

			MOVE.B      #TERMINAL_MODE,(CURSOR_MODE).W
			BRA.W       RESTART_CURSOR


SET_LED_MODE:		MOVE.B      #LED_MODE,(CURSOR_MODE).W


RESTART_CURSOR:		BSR.W       INITIALIZE_CURSOR
			RTS

			DCB.B 2190,0					; THESE ARE HERE TO PAD
			DCB.B 4096,255					; THE REST OF THE .BIN FILE
			END
