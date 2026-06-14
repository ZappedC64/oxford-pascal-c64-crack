; =====================================================================
;  Oxford Pascal  --  "LD"  bootstrap / disk loader   (annotated)
; =====================================================================
;  File ............ LD  (6146 bytes on disk)
;  Format .......... CBM PRG  ($00 $01 header = load address $0100)
;  Loads to ........ $0100 - $18FF
;  CPU ............. 6502 core (see "Host machine" note below)
;
;  Host machine note
;  -----------------
;  You described this as the 6509 / CBM-II build.  The 6502 opcode core
;  and the KERNAL jump table ($FFxx) are identical across all Commodore
;  8-bit machines, so the disassembly is valid either way -- BUT the
;  absolute addresses this code touches are the *Commodore 64* memory
;  map, not the CBM-II/6509 map:
;        $0277-$027A  keyboard buffer        (C64)
;        $C6          keyboard buffer count  (C64)
;        $A480        BASIC "main" / READY   (C64)
;        $0318/$0319  NMI vector             (C64)
;        $0801        BASIC program start    (C64)
;  i.e. this particular LD is the 6510/C64 release.  The 6509 build would
;  do the same work at its own equivalents.  Flagging it so the address
;  labels below make sense.
;
;  WHAT THIS FILE IS
;  -----------------
;  LD is the bootstrap that brings up the Pascal system.  Its interesting
;  half is a hand-rolled disk loader that pulls the main Pascal image off
;  the disk WITHOUT going through the directory -- it reads an absolute,
;  hard-coded physical track/sector and then walks the on-disk sector
;  chain itself.  That absolute-geometry load is the copy-protection
;  hook (see "PROTECTION" section near $17BE).
;
;  ZERO-PAGE / WORK LOCATIONS used by the loader
;  ---------------------------------------------
;     $45/$46  destination pointer (lo/hi) for bytes read from disk
;     $47      current TRACK   (also = "next track" link from each sector)
;     $48      current SECTOR  (also = "next sector" link)
;     $49      bytes-to-read in this sector (254 normally; short count on
;              the final sector of the chain)
;     $0D      per-sector byte counter
;     $62/$63  scratch: ASCII tens / ones digit from the bin->dec routine
;
;  KERNAL calls used (standard Commodore jump table)
;  -------------------------------------------------
;     $FFB7 READST   $FFBA SETLFS  $FFBD SETNAM  $FFC0 OPEN
;     $FFC3 CLOSE    $FFC6 CHKIN   $FFC9 CHKOUT  $FFCC CLRCHN
;     $FFCF CHRIN    $FFD2 CHROUT  $FFE7 CLALL
; =====================================================================


; ---------------------------------------------------------------------
;  $0100-$01FF : filler ($02).  $0203 is the cold-entry vector that
;  jumps into the loader proper.
; ---------------------------------------------------------------------
        * = $0203
ENTRY:  JMP  $1770            ; cold entry -> set up & run the disk loader


; ---------------------------------------------------------------------
;  $033C : AUTOBOOT stub.  Stuffs "RUN" + RETURN into the keyboard
;  buffer and drops into BASIC's ready loop, so the machine "types"
;  RUN by itself once this stub is reached.
; ---------------------------------------------------------------------
        * = $033C
AUTORUN:
        LDA  #$52            ; 'R'
        STA  $0277           ; keyboard buffer[0]
        LDA  #$55            ; 'U'
        STA  $0278           ; keyboard buffer[1]
        LDA  #$4E            ; 'N'
        STA  $0279           ; keyboard buffer[2]
        LDA  #$0D            ; RETURN
        STA  $027A           ; keyboard buffer[3]
        LDA  #$04
        STA  $C6             ; # chars waiting in keyboard buffer = 4
        JMP  $A480           ; -> BASIC main loop; it now "reads" RUN<CR>


; ---------------------------------------------------------------------
;  $1770 : LOADER SETUP  (the JMP at $0203 lands here)
;
;  - Redirects the NMI vector to $17BD, where the byte is $40 = RTI.
;    Effect: RUN/STOP-RESTORE (and any NMI) is swallowed by an immediate
;    RTI, so the user cannot break out of the loader while it runs.
;    >>> This is the anti-tamper half of the protection. <<<
;  - Closes everything, then opens two channels to drive 8:
;       file 15 = command channel, sent "I0"  (Initialize)
;       file  2 = "#"  (allocate a direct-access buffer in the drive)
; ---------------------------------------------------------------------
        * = $1770
SETUP:  LDA  #$BD
        STA  $0318           ; NMI vector lo  = $BD
        LDA  #$17
        STA  $0319           ; NMI vector hi  = $17   -> NMI now -> $17BD (=RTI)
        JSR  $FFE7           ; CLALL  - close all files/channels

        ; --- OPEN 15,8,15,"I0"  (initialize the drive) ---
        LDA  #$02            ; name length = 2
        LDX  #$B9
        LDY  #$17            ; name ptr = $17B9 ("I0")
        JSR  $FFBD           ; SETNAM
        LDA  #$0F            ; logical file 15
        LDX  #$08            ; device 8 (disk)
        LDY  #$0F            ; secondary 15 (command channel)
        JSR  $FFBA           ; SETLFS
        JSR  $FFC0           ; OPEN  -> sends "I0" to the drive

        ; --- OPEN 2,8,2,"#"  (open a direct-access buffer channel) ---
        LDA  #$01            ; name length = 1
        LDX  #$AA
        LDY  #$17            ; name ptr = $17AA ("#")
        JSR  $FFBD           ; SETNAM
        LDA  #$02            ; logical file 2
        LDX  #$08            ; device 8
        LDY  #$02            ; secondary 2  (buffer channel)
        JSR  $FFBA           ; SETLFS
        JSR  $FFC0           ; OPEN  -> drive gives us a raw buffer (#)
        JMP  $17BE           ; -> begin the sector-chain read


; ---------------------------------------------------------------------
;  $17AA : DOS command strings / scratch
;     $17AA      "#"                 (direct-access buffer name)
;     $17AB..    "U1:2 0 tt ss"      U1 = block-read into buffer #2,
;                                    drive 0; the tt/ss fields ($17B2/B3
;                                    and $17B5/B6) are patched at runtime
;                                    with the ASCII track & sector.
;     $17B9      "I0"                Initialize command
;     $17BD      $40 = '@' = RTI     (doubles as the NMI handler above)
; ---------------------------------------------------------------------
        * = $17AA
NAMEHASH:   .byte $23                       ; "#"
U1CMD:      .byte $55,$31,$3A,$32,$20,$30   ; "U1:2 0"
            .byte $20                       ; ' '
TRKTENS:    .byte $20                       ; track tens digit (patched)
TRKONES:    .byte $20                       ; track ones digit (patched)
            .byte $20                       ; ' '
SECTENS:    .byte $20                       ; sector tens digit (patched)
SECONES:    .byte $20                       ; sector ones digit (patched)
            .byte $00,$00
NAMEINIT:   .byte $49,$30                   ; "I0"
            .byte $55,$4A                   ; "UJ" (unused tail)
NMI_RTI:    .byte $40                       ; $17BD: RTI  (NMI lands here)


; =====================================================================
;  $17BE : MAIN SECTOR-CHAIN READ    <<< PROTECTION CORE >>>
;
;  The Pascal image is NOT loaded by filename through the directory.
;  Instead the loader starts at an ABSOLUTE physical sector --
;        TRACK 13 ($0D), SECTOR 5 ($05)
;  reads its 254 data bytes into $0801+, then takes the first two bytes
;  of that sector as the link to the NEXT (track,sector) and repeats,
;  exactly like the DOS does internally -- until the "next track" link
;  is 0, which marks the last sector (its "next sector" byte then holds
;  the count of valid bytes in that final block).
;
;  WHY A COPY FAILS:
;    Because the start point and the whole chain are absolute disk
;    geometry, a file-level copy (DOS COPY, a file copier, "save the
;    program out and back") relocates the data to wherever free space
;    happens to be -- almost never back to T13/S5 with an identical
;    chain.  On such a copy this loop reads whatever is physically at
;    13/5 (BAM, directory, or blank), loads garbage to $0801, and the
;    JMP $080F at the end runs into nonsense -> the copied disk "doesn't
;    work."  Only a true sector-for-sector (whole-disk) duplicate keeps
;    T13/S5 and the chain intact.
; =====================================================================
        * = $17BE
READCHAIN:
        LDA  #$0D
        STA  $47             ; START TRACK  = 13   (hard-coded)
        LDA  #$05
        STA  $48             ; START SECTOR = 5    (hard-coded)
        LDA  #$FE
        STA  $49             ; bytes to read this block = 254
        LDA  #$01
        STA  $45             ; dest ptr lo
        LDA  #$08
        STA  $46             ; dest ptr hi  -> load address $0801

        JSR  $182E           ; send "U1:2 0 13 05" -> drive reads that
                             ;   physical block into buffer #2
        JSR  $18ED           ; read byte 0 of the block...
        STA  $47             ;   = NEXT TRACK  (sector-chain link)
        JSR  $18ED           ; read byte 1 of the block...
        STA  $48             ;   = NEXT SECTOR (or last-byte count)
        JSR  $1825           ; if NEXT TRACK==0 this is the last block:
                             ;   set $49 = NEXT SECTOR (= valid byte count)
        JSR  $18ED           ; skip... (the 2 link bytes already consumed;
        JSR  $18ED           ;   re-sync read pointer over them)

        LDA  #$02
        STA  $0D             ; byte counter starts at 2 (past the 2 links)
COPYBYTE:
        JSR  $18ED           ; read one data byte from buffer #2
        JSR  $18E2           ; store it at ($45),Y and bump dest pointer
        INC  $0D
        LDA  $49
        CMP  $0D
        BNE  COPYBYTE        ; ...until $0D reaches the byte count $49

        LDA  $47             ; NEXT TRACK == 0 ?
        BEQ  DONE            ;   yes -> chain finished
        ; ---- follow the link to the next sector ----
        JSR  $182E           ; send "U1:2 0 <nextT> <nextS>" -> read it
        JSR  $18ED
        STA  $47             ; refresh NEXT TRACK from new block
        JSR  $18ED
        STA  $48             ; refresh NEXT SECTOR / final count
        JSR  $1825           ; handle last-block count again
        LDA  #$00
        STA  $0D             ; reset per-sector counter
        JMP  COPYBYTE        ; loop

DONE:   JSR  $18CA           ; drain the drive error channel
        LDA  #$02
        JSR  $FFC3           ; CLOSE file 2  (buffer)
        LDA  #$0F
        JSR  $FFC3           ; CLOSE file 15 (command)
        JMP  $080F           ; RUN the freshly-loaded Pascal image


; ---------------------------------------------------------------------
;  $1825 : if current TRACK link ($47) == 0 (last sector of chain),
;  copy the SECTOR byte ($48) into the byte-count ($49) -- on the final
;  block the "next sector" link field actually carries the number of
;  used bytes in that block.
; ---------------------------------------------------------------------
        * = $1825
LASTCNT:
        LDA  $47
        BNE  L_RET           ; not the last block -> leave $49 = 254
        LDA  $48
        STA  $49             ; last block: valid byte count = $48
L_RET:  RTS


; ---------------------------------------------------------------------
;  $182E : build and send the U1 block-read command for the current
;  ($47 track, $48 sector), then wait on the error channel.
;  Patches ASCII track into $17B2/$17B3 and sector into $17B5/$17B6,
;  then CHROUTs the 12-byte command "U1:2 0 tt ss" to file 15.
; ---------------------------------------------------------------------
        * = $182E
SENDU1:
        LDA  $47
        JSR  $1865           ; track -> ASCII tens($62)/ones($63)
        LDA  $62
        STA  $17B2           ; patch TRKTENS
        LDA  $63
        STA  $17B3           ; patch TRKONES
        LDA  $48
        JSR  $1865           ; sector -> ASCII tens/ones
        LDA  $62
        STA  $17B5           ; patch SECTENS
        LDA  $63
        STA  $17B6           ; patch SECONES
        LDX  #$0F
        JSR  $FFC9           ; CHKOUT -> file 15 (command channel)
        LDX  #$00
SU_LP:  LDA  $17AB,X         ; emit "U1:2 0 tt ss"
        JSR  $FFD2           ; CHROUT
        INX
        CPX  #$0C            ; 12 bytes
        BNE  SU_LP
        JSR  $FFCC           ; CLRCHN
        JSR  $18CA           ; read/await drive error-channel status
        RTS


; ---------------------------------------------------------------------
;  $1865 : convert byte in A (0-99) to two ASCII decimal digits,
;  tens -> $62, ones -> $63.  (<10 fast path stores '0' tens.)
; ---------------------------------------------------------------------
        * = $1865
BIN2DEC:
        CMP  #$0A
        BCS  B2D_BIG         ; >= 10 -> count tens
        CLC
        ADC  #$30            ; ones digit
        STA  $63
        LDA  #$30            ; tens = '0'
        STA  $62
        RTS
B2D_LP: INX                  ; tens counter
        BNE  B2D_SUB
B2D_BIG:LDX  #$00
B2D_SUB:TAY
        SEC
        SBC  #$0A
        BPL  B2D_LP          ; subtract 10s until negative
        TXA
        CLC
        ADC  #$30
        STA  $62             ; tens ASCII
        TYA
        CLC
        ADC  #$30
        STA  $63             ; ones ASCII (Y held the last remainder)
        RTS


; ---------------------------------------------------------------------
;  $188E : diagnostic print "T tt S ss" + CR to the screen.
;  (Developer/progress display; not required for the load.)
; ---------------------------------------------------------------------
        * = $188E
PRTTS:  LDA  #$0D
        JSR  $FFD2
        LDA  #$54            ; 'T'
        JSR  $FFD2
        LDA  #$20
        JSR  $FFD2
        LDA  $17B2           ; track tens
        JSR  $FFD2
        LDA  $17B3           ; track ones
        JSR  $FFD2
        LDA  #$20
        JSR  $FFD2
        LDA  #$53            ; 'S'
        JSR  $FFD2
        LDA  #$20
        JSR  $FFD2
        LDA  $17B5           ; sector tens
        JSR  $FFD2
        LDA  $17B6           ; sector ones
        JSR  $FFD2
        LDA  #$0D
        JSR  $FFD2
        RTS


; ---------------------------------------------------------------------
;  $18CA : read the drive error/status channel (file 15) until READST
;  reports end, returning the first status byte in A.  Used here only
;  to keep the channel drained / the drive in step; the returned code
;  is NOT compared in this module (so the on-disk key, if any, is the
;  sector geometry rather than a deliberate DOS error code).
; ---------------------------------------------------------------------
        * = $18CA
RDERR:  LDX  #$0F
        JSR  $FFC6           ; CHKIN  file 15
        LDX  #$00            ; (X scratch)
RE_LP:  JSR  $FFCF           ; CHRIN  error-channel byte
        PHA
        JSR  $FFB7           ; READST
        TAX
        BNE  RE_END          ; status set -> done
        PLA
        JMP  RE_LP
RE_END: JSR  $FFCC           ; CLRCHN
        PLA                  ; A = first/last status byte
        RTS


; ---------------------------------------------------------------------
;  $18E2 : store A at ($45),Y(=0) and advance the 16-bit dest pointer.
; ---------------------------------------------------------------------
        * = $18E2
PUTBYTE:
        LDY  #$00
        STA  ($45),Y         ; write to load address
        INC  $45
        BNE  PB_RET
        INC  $46
PB_RET: RTS


; ---------------------------------------------------------------------
;  $18ED : read one byte from file 2 (the drive buffer) and return it
;  in A, restoring default I/O channels afterward.
; ---------------------------------------------------------------------
        * = $18ED
GETBYTE:
        LDX  #$02
        JSR  $FFC6           ; CHKIN  file 2
        JSR  $FFCF           ; CHRIN  one byte
        PHA
        JSR  $FFCC           ; CLRCHN
        PLA
        RTS

; =====================================================================
;  END.  Summary of the protection:
;    1) $1770  NMI vector -> $17BD (RTI): STOP/RESTORE can't break in.
;    2) $17BE  Pascal image loaded from ABSOLUTE Track 13 / Sector 5 by
;              walking the raw sector chain, bypassing the directory.
;       -> A normal file copy doesn't preserve T13/S5+chain, so the
;          duplicate loads garbage and fails at JMP $080F.
;       -> Only a sector-level whole-disk copy reproduces it; or patch
;          $17BE to OPEN the image by filename instead of by T/S.
; =====================================================================
