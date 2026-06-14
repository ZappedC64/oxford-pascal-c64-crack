; =====================================================================
;  OXFORD PASCAL DEPROTECTOR        by Raj W.
;  CRACK.prg  --  one-step de-protector for a single 1541/1541-II
; =====================================================================
;  Does the whole job in one run:
;    1. (auto-starts on load -- $0100 stack-page trick, like LD)
;    2. "INSERT ORIGINAL DISK"  -> reuses LD's chain reader ($1770) to
;       pull the hidden image (Track 13/Sector 5 chain) into $0801-$1520
;    3. NOPs the 2nd-stage bad-sector check ($0881/$0888) in RAM
;    4. "INSERT WORK DISK"  -> writes a finished, self-contained "LD"
;       (the PASCAL-BOOT format) to the work disk
;  Then the work disk just needs the rest of the normal Pascal files copied
;  onto it; "LD" is already the de-protected boot. No separate PASCAL.SYS.
;
;  WHY A BYTE-BY-BYTE WRITER (not SAVE)
;  -----------------------------------
;  The output "LD" loads at $0100 and auto-starts via a stack page full of
;  $02 ($0100-$01FF).  At run time THIS program's own stack lives there, so
;  saving live memory would capture a corrupt stack page.  Instead we OPEN a
;  P,W file and emit every byte explicitly, synthesising:
;     $0100-$01FF -> $02              (clean auto-start stack page)
;     $0203-$0205 -> 4C 0F 08         (JMP $080F  = enter Pascal)
;     $0801-$1520 -> the patched image, read live from RAM
;     everything else -> $00
;  The result is independent of our runtime state and is byte-identical
;  (on stack page, entry vector and image) to the hand-built PASCAL-BOOT.
;
;  Memory: all code + strings live at $1560-$1707 -- free RAM ABOVE the
;  image read ($1520) and BELOW LD's reader ($1770).  Nothing in the
;  cassette buffer, so it is safe under JiffyDOS / fast-load carts.
;  Zero page used: $FB/$FC = output write pointer, $FD/$FE = print pointer.
;
;  Patches to the LD container:
;     $0203 : JMP $1770  ->  JMP INTRO     (4C 60 15)
;     $1822 : JMP $080F  ->  JMP WRITEOUT  (4C 87 15)
; =====================================================================

        * = $1560
; ----- intro + ask for the ORIGINAL disk -----
INTRO:  LDA #<S_TITLE
        STA $FD
        LDA #>S_TITLE
        STA $FE
        JSR PRINT            ; "OXFORD PASCAL DEPROTECTOR"
        LDA #<S_AUTH
        STA $FD
        LDA #>S_AUTH
        STA $FE
        JSR PRINT            ; "BY RAJ W."
        LDA #<S_ORIG
        STA $FD
        LDA #>S_ORIG
        STA $FE
        JSR PRINT            ; "INSERT ORIGINAL DISK..." (+ reassurance line)
        JSR KEYWAIT
        JMP $1770            ; LD reader: I0 + read T13/S5 chain to $0801;
                             ;   on completion it JMPs to WRITEOUT ($1822 patch)

; ----- patch the image, ask for WORK disk, write the cracked LD -----
WRITEOUT:
        LDA #$EA            ; NOP
        STA $0881           ; kill 2nd-stage check, branch 1  (was BNE)
        STA $0882
        STA $0888           ; ... branch 2                    (was BNE)
        STA $0889
        LDA #<S_WORK
        STA $FD
        LDA #>S_WORK
        STA $FE
        JSR PRINT            ; "INSERT WORK DISK, PRESS A KEY"
        JSR KEYWAIT
        ; OPEN 2,8,2,"@0:LD,P,W"  (@0: = save-replace; ,P,W = write a PRG)
        LDA #$09
        LDX #<ONAME
        LDY #>ONAME
        JSR $FFBD           ; SETNAM
        LDA #$02
        LDX #$08
        LDY #$02
        JSR $FFBA           ; SETLFS 2,8,2
        JSR $FFC0           ; OPEN
        LDX #$02
        JSR $FFC9           ; CHKOUT 2   (CHROUT now goes to the file)

        ; write pointer WP ($FB/$FC) = $0100; emit $0100..$18FF
        LDA #$00
        STA $FB
        LDA #$01
        STA $FC
WLOOP:  LDA $FC             ; --- decide the byte for address WP ---
        CMP #$01            ; page $01xx ?
        BNE W_CHK2
        LDA #$02            ;   -> auto-start stack fill
        JMP W_EMIT
W_CHK2: CMP #$02            ; page $02xx ?
        BNE W_CHKIMG
        LDA $FB             ;   entry vector bytes at $0203/$0204/$0205
        CMP #$03
        BNE W_C4
        LDA #$4C            ;   JMP opcode
        JMP W_EMIT
W_C4:   CMP #$04
        BNE W_C5
        LDA #$0F            ;   $080F lo
        JMP W_EMIT
W_C5:   CMP #$05
        BNE W_ZERO
        LDA #$08            ;   $080F hi
        JMP W_EMIT
W_CHKIMG:                   ; image window $0801-$1520 -> read live RAM
        CMP #$08            ; (A = WP hi)
        BCC W_ZERO          ;   hi < $08
        CMP #$15
        BCC W_LIVE          ;   $08..$14 -> live
        BNE W_ZERO          ;   hi > $15
        LDA $FB             ;   hi == $15: only lo <= $20
        CMP #$21
        BCC W_LIVE
W_ZERO: LDA #$00            ; filler
        JMP W_EMIT
W_LIVE: LDY #$00
        LDA ($FB),Y         ; live image byte
W_EMIT: JSR $FFD2           ; CHROUT -> file 2
        INC $FB
        BNE W_NINC
        INC $FC
W_NINC: LDA $FC
        CMP #$19            ; reached $1900 ? (wrote through $18FF)
        BNE WLOOP

        JSR $FFCC           ; CLRCHN
        LDA #$02
        JSR $FFC3           ; CLOSE 2
        LDA #<S_DONE
        STA $FD
        LDA #>S_DONE
        STA $FE
        JSR PRINT           ; "DONE. CRACKED 'LD' WRITTEN."
        JMP $A480           ; back to BASIC

; ----- helpers -----
PRINT:  LDY #$00
PRLP:   LDA ($FD),Y
        BEQ PRDONE
        JSR $FFD2
        INY
        BNE PRLP
PRDONE: RTS
KEYWAIT:LDA #$00
        STA $C6             ; clear keyboard buffer count
KWLP:   JSR $FFE4           ; GETIN
        BEQ KWLP
        RTS

; ----- data -----
ONAME:  .text "@0:LD,P,W"
S_TITLE:.byte $0D
        .text "OXFORD PASCAL DEPROTECTOR"
        .byte $0D,$00
S_AUTH: .text "BY RAJ W."
        .byte $0D,$0D,$00
S_ORIG: .text "INSERT ORIGINAL DISK, PRESS A KEY"
        .byte $0D
        .text "(NO DATA IS BEING WRITTEN TO THE ORIGINAL DISK)"
        .byte $0D,$00
S_WORK: .byte $0D
        .text "INSERT WORK DISK, PRESS A KEY"
        .byte $0D,$00
S_DONE: .byte $0D
        .text "DONE. CRACKED 'LD' WRITTEN."
        .byte $0D,$00
