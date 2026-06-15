# De-protecting Oxford Pascal (C64) — single-drive 1541/1541-II

## OXFORD PASCAL DEPROTECTOR — by Raj W.

## The two protection layers
1. **`LD` (boot loader).** The Pascal system image is **not a directory file**
   — it lives at an absolute **Track 13 / Sector 5** sector-chain, and `LD`
   hand-reads it (`$17BE` in `LD.asm`). A normal *file* copy never reproduces
   that hidden chain, so a copied disk boots `LD`, reads garbage, and dies.
   (`LD` also redirects the NMI vector to an `RTI` so RUN/STOP-RESTORE can't
   break the load.)
2. **The loaded Pascal program (the image itself).** Right after the
   `OXFORD Pascal v1.0` banner it issues `U1:2 0 13 9` (read
   **Track 13 / Sector 9**) and demands
   the drive return DOS error **23 = READ ERROR** — the master disk has that
   sector written with a deliberately bad checksum. A clean copy returns error
   00, the check fails, and it falls into an infinite loop (banner-then-freeze).
   See `PASCAL-STARTUP.asm`, `$0871`-`$088D`.

`CRACK.prg` defeats both: it loads the image by following the chain itself
(ignoring the directory), NOPs the bad-sector check in RAM, and writes out a
clean self-contained loader that needs neither the hidden chain nor the bad
sector.

---

## Procedure (one drive, real 1541 / 1541-II)

### Step 1 — put CRACK on a work disk
Format a work disk if needed and transfer `CRACK.prg` onto it (ZoomFloppy /
XUM1541 `cbmwrite`, an SD2IEC, a second drive, etc.). Use an uppercase name:
`CRACK`.

```
OPEN 1,8,15,"N0:WORK,01":CLOSE 1        (format, if needed)
```

### Step 2 — run it
With the **work disk** in the drive:

```
LOAD"CRACK",8,1
```

It **auto-runs** — no `SYS` needed. (These `$0100`-loading programs fill the
stack page with `$02`, so the LOAD's own `RTS` lands on the `$0203` entry and
the program starts itself, exactly like the original `LD`.)

Then follow the prompts:

1. Banner: `OXFORD PASCAL DEPROTECTOR / BY RAJ W.`
2. **`INSERT ORIGINAL DISK, PRESS A KEY`** — insert the original, press a key.
   It reads the hidden Track 13/Sector 5 image into RAM and NOPs the second
   (bad-sector) check in memory. *No data is written to the original disk.*
3. **`INSERT WORK DISK, PRESS A KEY`** — put the work disk back, press a key.
   It writes a finished, de-protected `LD` and prints
   **`DONE. CRACKED 'LD' WRITTEN.`**

### Step 3 — copy the rest of the files
Copy every **normal** file from the original disk onto the work disk with any
file copier (editor, compiler, runtime, the boot/menu, etc.). These copy fine;
only the hidden image didn't, and `CRACK` just recreated that as the new `LD`.

### Done
Boot the work disk. The new `LD` loads at `$0100` (same as the original),
auto-starts, runs the patched Pascal image directly (no second file, no disk
read, no protected sector), and comes straight up. The disk is now 100% normal
files and duplicates with any file copier indefinitely.

---

## How CRACK.prg works (reference)
- Reuses `LD`'s own chain reader at `$1770`; on completion the reader tail
  (`$1822`) is repointed to CRACK's `WRITEOUT`.
- Patches the image in RAM: `$0881/$0882/$0888/$0889 <- $EA` (NOPs the two
  `BNE`s of the bad-sector check).
- Writes the output `LD` **byte-by-byte through a `P,W` channel** rather than
  `SAVE`, synthesising each byte: `$02` across the auto-start stack page
  (`$0100-$01FF`), `4C 0F 08` (`JMP $080F`) at `$0203`, the live patched image
  at `$0801-$1520`, and `$00` elsewhere. This makes the output independent of
  run-time state and byte-correct.
- All of CRACK's code/strings live in free RAM at **`$1560-$1707`** — above the
  image read (`$1520`), below the reader (`$1770`), and **nothing in the
  cassette buffer**, so it is safe under JiffyDOS and fast-load cartridges.

## Notes
- Make sure the work disk is formatted with free space for the ~6K `LD`; the
  `@0:` open replaces any existing `LD`.
- Assumed boot filename is `LD` (give the output whatever name your boot/menu
  actually loads). Everything else is verified against the real binaries.

## Files
- `CRACK.prg` / `CRACK.asm` — the one-step de-protector
- `LD.asm` — annotated disassembly of the original boot loader
- `PASCAL-STARTUP.asm` — annotated disassembly of the Pascal startup +
  second-layer bad-sector check
