; =====================================================================
;  OXFORD Pascal v1.0  (c) O.C.S.S. & D. Goodman 1984  --  C64
;  PASCAL.SYS  startup / second copy-protection layer   (annotated)
; =====================================================================
;  File ....... PASCAL.SYS   (3362 bytes)
;  Format ..... CBM PRG, load $0801 - $1520
;  Entry ...... BASIC stub line 10 "SYS 2063" ($080F)  (= JMP $080F)
;
;  This is the image that the boot loader (LD / LD-CRACKED) pulls in and
;  runs. After drawing the title screen it performs a SECOND, independent
;  protection check -- a deliberately-corrupt sector -- before handing
;  control to the Pascal interpreter relocated at $C000.
;
;  >>> THE PROTECTION (and its patch) IS AT $0877-$088D, below. <<<
;
;  Zero page / hardware used here
;     $25/$26  source ptr for the runtime relocation copy
;     $27/$28  dest   ptr for the relocation copy
;     $3B/$3C  runtime pointer init ($0A00)
;     $8A/$8B/$8C  a 3-byte "JMP $C00D" trampoline built at $08D3
;     $0318/$0319  NMI vector (pointed at $C00C)
;     $D018        VIC-II screen/charset base register
;
;  KERNAL: $FFBA SETLFS  $FFBD SETNAM  $FFC0 OPEN  $FFC3 CLOSE
;          $FFC6 CHKIN   $FFCC CLRCHN  $FFCF CHRIN $FFD2 CHROUT
;          $FFB7 READST  $FFE7 CLALL
; =====================================================================


; ---------------------------------------------------------------------
;  $0801 : BASIC bootstrap line  ->  10 SYS 2063
; ---------------------------------------------------------------------
        * = $0801
        .byte $0D,$04,$0A,$00          ; link + line# 10
        .byte $9E                      ; SYS token
        .text "(2063)"                 ; = $080F
        .byte $00,$00,$00              ; end of BASIC


; ---------------------------------------------------------------------
;  $080F : COLD START
; ---------------------------------------------------------------------
        * = $080F
START:
        LDA #$0C
        STA $0318           ; NMI vector lo
        LDA #$C0
        STA $0319           ; NMI vector hi   -> NMI = $C00C (runtime handler)

        LDA #$17
        STA $D018           ; VIC: screen @ $0400, character set @ $1800
                            ;      (selects Pascal's custom font, which is
                            ;       why the banner renders as proper text)

        ; ----- print the title / "LOADING..." banner -----
        LDX #$00
BANLP:  LDA BANNER,X
        BEQ RELOC           ; stop at the 0 terminator
        JSR $FFD2           ; CHROUT
        INX
        BNE BANLP

        ; ----- relocate the interpreter image up to $C000 -----
        ; copy pages $0A..$18  ->  $C0..$CE  (the $C000 Pascal runtime)
RELOC:  LDA #$0A
        STA $26             ; source hi  ($0A00)
        LDA #$C0
        STA $28             ; dest   hi  ($C000)
        LDY #$00
        STY $25             ; source lo = 0
        STY $27             ; dest   lo = 0
RLP:    LDA ($25),Y
        STA ($27),Y
        INY
        BNE RLP
        INC $26
        INC $28
        LDA $28
        CMP #$CF            ; until dest hi reaches $CF (copied $C000-$CEFF)
        BNE RLP


; =====================================================================
;  $084A : SECOND COPY-PROTECTION CHECK    <<< the freeze lives here >>>
;
;  Opens the disk command channel and issues
;        U1:2 0 13 9   = read Track 13, Sector 9 into buffer #2
;  then reads the drive ERROR channel and demands the code be "23".
;  DOS error 23 = READ ERROR (data-block checksum mismatch). The master
;  disk has T13/S9 written with a bad checksum on purpose, so the genuine
;  disk returns 23. A normal copy has a clean T13/S9 -> error "00" -> the
;  two BNEs branch to $089E, which is an INFINITE LOOP that fills RAM with
;  $02 (the hang you see right after the banner).
;
;  PATCH: NOP both BNEs so the error code is read but ignored; execution
;  always falls through to the pass path. 4 bytes:
;        $0881:  D0 1B (BNE $089E) -> EA EA (NOP NOP)
;        $0888:  D0 14 (BNE $089E) -> EA EA (NOP NOP)
;  (The supplied patched PASCAL.SYS already has this applied.)
; =====================================================================
PROT:   JSR $FFE7           ; CLALL - close everything

        LDA #$01            ; name len 1
        LDX #<NAMEHASH
        LDY #>NAMEHASH      ; -> "#"
        JSR $FFBD           ; SETNAM
        LDA #$02
        LDX #$08
        LDY #$02
        JSR $FFBA           ; SETLFS 2,8,2
        JSR $FFC0           ; OPEN  2,8,2,"#"   (direct-access buffer)

        LDA #$0B            ; name len 11
        LDX #<U1CMD
        LDY #>U1CMD         ; -> "U1:2 0 13 9"
        JSR $FFBD           ; SETNAM
        LDA #$0F
        LDX #$08
        LDY #$0F
        JSR $FFBA           ; SETLFS 15,8,15
        JSR $FFC0           ; OPEN  15,8,15,"U1..."  -> drive reads T13/S9

        LDX #$0F
        JSR $FFC6           ; CHKIN  (error channel, file 15)
        JSR $FFCF           ; CHRIN  -> 1st error digit
        CMP #$32            ; '2' ?
        NOP                 ; <-- was BNE $089E  (patched out)
        NOP
        JSR $FFCF           ; CHRIN  -> 2nd error digit
        CMP #$33            ; '3' ?
        NOP                 ; <-- was BNE $089E  (patched out)
        NOP
        JSR DRAINCLOSE      ; drain + close channels
        JMP CONTINUE        ; -> real startup  ($08D3)

NAMEHASH:.text "#"
        .byte $00
U1CMD:  .text "U1:2 0 13 9"
        .byte $00,$00

; ----- failure path (now unreachable after the patch) -----
FAIL:   JSR DRAINCLOSE
        LDX #$00
HANG:   LDA #$02
        STA PROT,X          ; scribble $02 across the code...
        INX
        JMP HANG            ; ...forever  (deliberate lock-up)


; ---------------------------------------------------------------------
;  $08AC : read/drain the error channel, then close the disk files.
;  Reads bytes until READST reports end, then CLOSE 2 / CLOSE 15 / CLRCHN.
; ---------------------------------------------------------------------
DRAINCLOSE:
        JSR $FFCF           ; CHRIN
        JSR $FFB7           ; READST
        TAX
        BEQ DRAINCLOSE      ; loop until status != 0
        LDA #$02
        JSR $FFC3           ; CLOSE 2
        LDA #$0F
        JSR $FFC3           ; CLOSE 15
        JSR $FFCC           ; CLRCHN
        RTS


; ---------------------------------------------------------------------
;  $08D3 : CONTINUE - final runtime init, then enter the interpreter.
;  Builds a "JMP $C00D" trampoline in zero page ($8A-$8C), primes the
;  runtime, and cold-starts the relocated Pascal system at $C6E1.
; ---------------------------------------------------------------------
CONTINUE:
        LDA #$4C
        STA $8A            ; opcode JMP
        LDA #$0D
        STA $8B            ; lo
        LDA #$C0
        STA $8C            ; hi      -> $8A = "JMP $C00D"
        JSR $C18A          ; runtime init entry

        LDA #$0A
        STA $3B
        LDA #$00
        STA $3C            ; runtime pointer = $0A00
        STA $C001
        LDX #$01
        STX $C002
        LDX #$04
        STX $C000          ; runtime control bytes
        JSR $08FD          ; (further init)
        JMP $C6E1          ; ENTER OXFORD PASCAL  (interpreter cold start)


; ---------------------------------------------------------------------
;  $094F : title banner ($93 = clear screen, $0D = CR, $00 = end).
;  Stored in Pascal's font encoding; renders as:
;     OXFORD Pascal v1.0
;     (c) O.C.S.S. & D.GOODMAN  1984
;     LOADING...
; ---------------------------------------------------------------------
        * = $094F
BANNER: .byte $93, $0D, $0D
        .text "oxford pASCAL V1.0 "
        .byte $0D
        .text "(C) o.c.s.s. & d.goodman  1984."
        .byte $0D, $0D
        .text "LOADING..."
        .byte $0D, $00
