; disk.s — CBM file I/O via direct KERNAL calls
; Owner: doc/modules/disk.md
;
; KERNAL SETLFS/SETNAM/OPEN/CLOSE/CHKIN/CHKOUT/CHRIN/CHROUT/
; LOAD/CLRCHN/READST.  SAVE is not used: PRG save writes the
; header and payload through CHROUT.

        .include "platform.inc"
        .macpack longbranch
        .include "log.inc"
.include "macros.inc"

        .export floppy_read_status, floppy_cmd, fl_buf
        .export list_directory, disk_abort
        .export disk_load_prg, disk_save_prg
        .export disk_read_prg, fs_type  ; repl.s: `D`'s read
.ifdef PLATFORM_DISK_ACC
        .export callback                ; repl.s: `s`'s byte routine (sv_byte)
.endif
        .export disk_load_seq, disk_save_seq
        .export disk_seq_bytes, disk_seq_lines
        .export fs_key, fs_name, fs_unit, fs_open, fs_getc, fs_put, fs_close

        .import puts_imm, log_open, log_close   ; log.s
        .import io_putc, io_putdec
        .import io_getc, io_kbhit
        .import newline
        .importzp cur_device                    ; zp.s
        .importzp rp_ptr2                       ; zp.s: fs_name's name
.ifdef PLATFORM_DIR_BUFFER
        .importzp disk_ptr                      ; m65: the directory walk
.endif
        .import str_dir_brk, str_dir_l, str_semi_sp, str_blk_suf
        .import str_free_suf

CH_STOP = 3

; ── ZP temporaries ──────────────────────────────────────
        .importzp _io_tmp, _io_scr      ; shared with cse_io (zp.s)

; ── BSS ──────────────────────────────────────────────────
        .segment "BSS"
; callback first, on an even address: `jmp (callback)` must not read
; its vector across a page, which the NMOS CPUs take from the page's
; own start ($xxFF, $xx00)
        .align 2
callback:        .res 2     ; function pointer for SEQ I/O
disk_seq_bytes: .res 2
disk_seq_lines: .res 2
eof_flag:        .res 1     ; the last READST of a read (fs_getc)
        .assert eof_flag = disk_seq_bytes + 4, error, "fs_open clears the counters and eof_flag as one run"
fl_buf:          .res 32
fs_key:          .res 19    ; '"', the unit, the name (<= 16), NUL (disk.md § fs_key)
open_buf:        .res 28    ; fs_open's open string
fs_type:         .res 1     ; fs_open: the file's type ('s' / 'p' / 'u': the
                            ;   name's own suffix, else the caller's)

; ═════════════════════════════════════════════════════════
; fs_name — the name at rp_ptr2 (NUL-terminated, CSE's view) into
; fs_key: '"', the unit, the name after its prefix, NUL.  A leading
; one- or two-digit N (4-30) and ':' with a name after it is the unit;
; else the unit is cur_device and the name is as written (0: / 1: the
; DOS's drive).  Out: C = 0 and X = the name's length; C = 1 when the
; name is over 16 characters.  KERNAL-free (disk.md § fs_name).
; Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
        SEG_XCODE
fs_name:
        lda #$22                ; '"': no label begins so
        sta fs_key
        jsr fs_unit
        stx fs_key+1
        ldx #0
@cp:    lda (rp_ptr2),y
        sta fs_key+2,x
        beq @ok
        iny
        inx
        cpx #17
        bcc @cp
        rts                     ; C = 1: over 16 characters
@ok:    clc
        rts

; fs_unit — fs_name's parse alone: X = the unit of the text at rp_ptr2
; (its prefix's, else cur_device), Y = the prefix's length (0: none).
; Nothing written.  Clobbers A.  (The REPL's `$`, the editor's status
; bar.)
fs_unit:
        ldy #0
        jsr @digit
        bcs @asis               ; no digit first
        tax                     ; the first digit
        iny
        jsr @digit
        bcs @colon              ; one digit: X the value
        cpx #4
        bcs @asis               ; 40 and up
        adc @tens,x             ; (C = 0)
        tax
        iny
@colon: lda (rp_ptr2),y         ; then ':' and a name after it
        cmp #':'
        bne @asis
        cpx #4
        bcc @asis
        cpx #31
        bcs @asis
        iny
        lda (rp_ptr2),y
        bne @unit
@asis:  ldy #0
        ldx cur_device
@unit:  rts
@digit: lda (rp_ptr2),y         ; C = 0: A = a decimal digit's value
        eor #$30
        cmp #10
        rts
@tens:  .byte 0, 10, 20, 30

        .segment "CODE"

; ═════════════════════════════════════════════════════════
; fs_open — the stream on LFN 2 / SA 2: the open string from fs_key's
; name in open_buf, opened on fs_key's unit, the channel redirected.
;   In:  A = mode ('r'/'w'), X = type ('s' or 'p').
;   Write mode prepends "@:" (save-with-replace).  Appends
;   ",<type>,<mode>" — only ",<mode>" if the name already ends with
;   ",s" / ",p" / ",u" (the type then the name's: fs_type), nothing if
;   it ends with ",r" / ",w" (fs_type that letter: no PRG).
;   Out: C = 0: open, CHKIN 2 ('r') or CHKOUT 2 ('w'); the counters
;        cleared (disk_seq_bytes 0, disk_seq_lines 1: N CRs are N + 1
;        lines), eof_flag 0.
;        C = 1 on an OPEN error: LFN 2 closed again — the KERNAL keeps
;        the file-table entry when the device fails, so a later OPEN 2
;        would be refused —, the status in fl_buf, A = 1, X = 0.
;   Clobbers: A, X, Y, open_buf.
; ═════════════════════════════════════════════════════════
.proc fs_open
        sta @mode
        stx fs_type
        ldx #0
        cmp #'w'
        bne @copy
        lda #'@'
        sta open_buf
        lda #':'
        sta open_buf+1
        ldx #2
@copy:  ldy #0
@cp:    lda fs_key+2,y
        beq @suffix
        sta open_buf,x
        inx
        iny
        bne @cp

@suffix:
        ; What the name already ends with:
        ;   ,s or ,p → append ,<mode> (type already set)
        ;   ,r or ,w → already complete, done
        ;   other → append ,<type>,<mode>
        cpx #2
        bcc @add_full
        lda open_buf-2,x        ; the comma candidate
        cmp #','
        bne @add_full           ; no comma → full suffix needed
        lda open_buf-1,x        ; the last char
        cmp #'r'
        beq @whole
        cmp #'w'
        beq @whole
        cmp #'s'
        beq @typed
        cmp #'p'
        beq @typed
        cmp #'u'
        bne @add_full
@typed: sta fs_type             ; the name's own type
        beq @add_mode           ; (always: the compare matched)
@whole: sta fs_type             ; ,r / ,w: no PRG
        beq @done               ; (always)

@add_full:                      ; ,<type> — then ,<mode> below
        lda #','
        sta open_buf,x
        inx
        lda fs_type
        sta open_buf,x
        inx
@add_mode:
        lda #','
        sta open_buf,x
        inx
        lda @mode
        sta open_buf,x
        inx

@done:  txa                     ; A = the length
        ldx #<open_buf
        ldy #>open_buf
        KCALL SETNAM
        lda #2
        tay
        jsr _open_lfn
        bcs @fail
        lda #0                  ; the counters and eof_flag 0 (one run),
        ldx #4                  ;   then disk_seq_lines 1: N CRs are
:       sta disk_seq_bytes,x    ;   N + 1 lines
        dex
        bpl :-
        inc disk_seq_lines
        ldx #2                  ; LFN 2
        lda @mode
        cmp #'w'
        beq @out
        KCALL CHKIN
        clc
        rts
@out:   KCALL CHKOUT
        clc
        rts
@fail:  jsr _close2
        jmp _disk_fail          ; C = 1, A = 1, X = 0

        .segment "BSS"      ; CODE stays read-only
@mode:  .res 1
        .segment "CODE"
.endproc

; ═════════════════════════════════════════════════════════
; fs_getc — the stream's next byte: A = the byte, X = 0; A = X = $FF at
; the end of the file or after a read error (the byte that came with
; the error is not the file's), and on every call after.  A returned
; byte is counted (_seq_count).  eof_flag = the last READST, read at
; once after CHRIN.  Clobbers A, X, Y.
; fs_put — A to the stream (CHROUT), counted.  Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
fs_getc:
        lda eof_flag            ; the last byte came with EOI or an
        bne @end                ;   error: the end
        KCALL CHRIN
        pha
        KCALL READST
        sta eof_flag
        and #$83                ; an error bit: no byte
        bne @err
        pla
        jsr _seq_count
        ldx #0
        rts
@err:   pla
@end:   lda #$FF
        tax
        rts

fs_put:
        jsr _seq_count
        KJMP  CHROUT

; ═════════════════════════════════════════════════════════
; fs_close — the end of every LFN 2 transfer: CLRCHN, CLOSE 2, then
; the drive's status into fl_buf (the drive may refuse a file it
; accepted at OPEN: write protect, disk full, a missing file).
;   Out: A = 0, X = 0, Z = 1 when the status code is 0x and no read
;        ended in an error; else A = 1, X = 0, Z = 0.
; _disk_fail — a failed OPEN's end: the status into fl_buf, A = 1,
; X = 0, Z = 0, C = 1.  _fail_ret — just the return values.
; ═════════════════════════════════════════════════════════
fs_close:
        KCALL CLRCHN
        jsr _close2
        jsr floppy_read_status
        lda eof_flag
        and #$83                ; a read ended in an error
        bne _fail_ret
        tax
        lda fl_buf
        eor #'0'                ; "0x,..." → 0
        bne _fail_ret
        rts
_disk_fail:
        jsr floppy_read_status
_fail_ret:
        ldx #0
        lda #1
        sec
        rts

; ═════════════════════════════════════════════════════════
; _open_lfn — SETLFS A, fs_key's unit, Y, the banks (m65, c128), OPEN.
;   Out: C = 1 on an OPEN error.  Clobbers A, X, Y.
; _setlfs — the same without the OPEN (the PRG LOAD).
; _close2 — CLOSE 2.  Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
_open_lfn:
        jsr _setlfs
        KJMP  OPEN
_setlfs:
        ldx fs_key+1            ; the unit (fs_name: the prefix's or cur_device)
.ifdef PLATFORM_BANKS
        KCALL SETLFS
        PLAT_SETBNK , rts       ; the data the user's, the name CSE's
.else
        KJMP SETLFS
.endif
; ═════════════════════════════════════════════════════════
; disk_abort — the end of a transfer a warm start abandons (main.s
; refresh_body: RUN/STOP+RESTORE or a kernel fault during l, s, $ or an
; assembly reading an included file): the default channels back, CSE's
; files closed — 14 (status), 3 (the c64's and the c128's listing), 2
; (the stream), falling into _close2.  A CLOSE of a file not open does
; nothing.  Clobbers A, X, Y.
; ═════════════════════════════════════════════════════════
disk_abort:
        KCALL CLRCHN
        lda #14
        KCALL CLOSE
.ifndef PLATFORM_DIR_BUFFER
        lda #DIR_LFN            ; (the m65's listing LOADs: no file)
        KCALL CLOSE
.endif
_close2:
        lda #2
        KJMP  CLOSE

; ═════════════════════════════════════════════════════════
; floppy_read_status — read drive error channel into fl_buf
; floppy_cmd — the same after a DOS command: A = its length, X / Y →
;   its text (CSE's own memory, where the KERNAL reads a name).  The
;   text is the OPEN's name, which an OPEN
;   on the command channel sends as a command (disk.md).
; ═════════════════════════════════════════════════════════
floppy_read_status:
        lda #0                  ; no command: an empty name sends nothing
.proc floppy_cmd
        KCALL SETNAM            ; first: the probe leaves the name alone
        ; Probe the drive first: OPEN with an empty name sends nothing,
        ; and CHKIN on a missing device hangs in the KERNAL's talk
        ; turnaround (TKSA waits for a talker to pull CLK).
        ; ST is read, never the flags UNLSN leaves: the c128's ends with
        ; lda $DD00, N the DATA line, set with a drive or without.
        ; m65: no KERNAL cell is written: LISTEN starts a new operation
        ; and READSS reports it.
        lda #0
        sta fl_buf              ; empty status if no drive answers
.ifdef PLATFORM_ST_CELL
        jsr _probe
.else
        lda fs_key+1            ; the unit of the last name
        KCALL LISTEN
        KCALL UNLSN
        KCALL READST
.endif
        bmi @done               ; device not present

        ; OPEN 14,8,15,"" (or the command)
        lda #14                 ; lfn
        ldy #15                 ; secondary (command channel)
        jsr _open_lfn
        bcs @done

        ; CHKIN 14
        ldx #14
        KCALL CHKIN

        ; read bytes into fl_buf, the line's CR dropped
        ldy #0
@read:  KCALL READST
        bne @close              ; any status = done
        KCALL CHRIN
        cpy #30                 ; buffer limit
        bcs @close
        cmp #$0D
        beq @read
        sta fl_buf,y
        iny
        bne @read

@close:
        ; NUL-terminate
        lda #0
        sta fl_buf,y

        KCALL CLRCHN
        lda #14
        KJMP  CLOSE
@done:  rts
.endproc

.ifdef PLATFORM_ST_CELL
; _probe — ST cleared, LISTEN / UNLSN to the current device, A := ST
; (N: no device).  floppy_read_status's and list_directory's probe.
_probe:
        lda #0
        sta ST
        lda fs_key+1            ; the unit of the last name
        KCALL LISTEN
        KCALL UNLSN
        lda ST
        rts
.endif

; ═════════════════════════════════════════════════════════
; list_directory — the directory listing of fs_key's unit
;   In: A = the length of the listing's name, X / Y → the name ("$",
;       "$:pattern"; CSE's own memory); fs_key+1 = the unit (the REPL's `$`:
;       cur_device, so its status read after the listing is that
;       device's).
;
; c64: streams the listing — OPEN "$" (SA 0) on DIR_LFN, CHKIN, CHRIN
; — and prints each entry as it arrives: no buffer, so nothing of the
; user's memory is written (the workspace from $0801 and the source
; text above it stay; disk.md § list_directory).  The device is probed
; first (LISTEN / UNLSN): CHKIN on a missing one hangs in the KERNAL.
; The KERNAL's channel I/O is what MEGA65/open-roms#116 and #117 break,
; so on the Open ROMs' C64 build the listing is empty (TODO § OR1).
; m65: KERNAL LOAD into DIR_BUF (CSE's reserve 2.D000, DIR_BANK), then
; the same walk over the buffer — the user's memory untouched too.
; Both read the BASIC-style lines through @rd.
;
; Output format:
;   ; "disk name" id
;   l "filename,p"; 83 blocks
;   l "test,s"; 1 blocks
;   ; 520 blocks free.
; ═════════════════════════════════════════════════════════
.ifndef PLATFORM_DIR_BUFFER
DIR_LFN = 3                     ; the listing's file (SEQ uses 2, status 14)
.endif
.proc list_directory
        KCALL SETNAM            ; the caller's name: "$", "$:pattern"

.ifndef PLATFORM_DIR_BUFFER
        jsr _probe              ; probe: CHKIN on a missing device hangs
        jmi @err                ; device not present: nothing printed
        lda #DIR_LFN            ; SETLFS DIR_LFN,device,0 — the listing
        ldy #0
        jsr _open_lfn           ;   and OPEN
        jcs @close
        ldx #DIR_LFN
        KCALL CHKIN
        jcs @close
        lda #0
        sta @eof
        jsr @rd                 ; the load address: skipped
        jsr @rd
.else
        ; SETLFS 0,device,0  (SA=0 → load to given address)
        lda #0
        ldx fs_key+1
        ldy #0
        KCALL SETLFS            ; (not _setlfs: its SETBNK is the user's)

        ; LOAD the directory to DIR_BUF, CSE's reserve 2.D000
        PLAT_SETBNK DIR_BANK
        lda #0                  ; 0 = LOAD (not VERIFY)
        ldx #<DIR_BUF
        ldy #>DIR_BUF
        KCALL LOAD
        jcs @err                ; carry set = error

        ; X/Y = end address after LOAD; save as limit
        stx @end_lo
        sty @end_hi

        ; disk_ptr = the read pointer into the loaded data (DIR_BUF)
        ; (disk_ptr is free here: list_directory takes no filename)
        lda #<DIR_BUF
        sta disk_ptr
        lda #>DIR_BUF
        sta disk_ptr+1
        FAR_BANK disk_ptr, DIR_BANK
.endif

        lda #0
        sta @is_first           ; first entry = header

@entry:
        ; A line: the link (0: the end), the block count, the text
        jsr @rd
        sta @blocks             ; (the link's low byte, for the test)
        jsr @rd
        ora @blocks
        jeq @done               ; link = 0: no more lines
        jsr @rd
        sta @blocks
        jsr @rd
        sta @blocks+1

        ; Read line text into fl_buf (terminated by $00), at most 30
        lda #0
        sta @textlen
@rdtxt: jsr @rd
        beq @got_line           ; $00 = line end
        ldy @textlen
        cpy #30
        bcs @rdtxt              ; truncate: skip but keep reading
        sta fl_buf,y
        iny
        sty @textlen
        bne @rdtxt              ; (always: Y at most 30)
@got_line:
        ldy @textlen
        lda #0
        sta fl_buf,y            ; NUL-terminate

        ; ── Header (first entry) ──────────────────────────────
        lda @is_first
        bne @not_header
        inc @is_first

        ; A log info line: "; " (log_open), then everything from the first
        ; " on inverted.  Filter $12/$92 control chars, convert $A0→$20
        ; (shifted space).
        ldy #LOG_INFO
        jsr log_open

        ; Scan to first " in fl_buf
        ldx #0
@hdr_skip_pre:
        lda fl_buf,x
        beq @hdr_done
        cmp #'"'
        beq @hdr_inv
        inx
        bne @hdr_skip_pre

        ; Print from first " to end of text, all inverted
@hdr_inv:
        lda fl_buf,x
        beq @hdr_done
        cmp #$12                ; RVS ON — skip
        beq @hdr_next
        cmp #$92                ; RVS OFF — skip
        beq @hdr_next
        cmp #$A0                ; shifted space → regular space
        bne :+
        lda #' '
:       jsr @putc_inv
@hdr_next:
        inx
        bne @hdr_inv

@hdr_done:
        jsr log_close
        jmp @check_stop

        ; ── File entry or blocks-free ─────────────────────────
@not_header:
        ; Scan for opening quote to distinguish file from "blocks free"
        ldy #0
@find_q:
        lda fl_buf,y
        beq @no_quote
        cmp #'"'
        beq @found_q
        iny
        bne @find_q

@no_quote:
        ; "; N blocks free." — always the last entry, a log info line
        ldy #LOG_INFO
        jsr log_open
        jsr @blocks_num
        puts str_free_suf       ; " free"
        lda #'.'
        jsr io_putc
        jsr log_close
        jmp @done

        ; ── File entry: l "name,t"  ; NNN ─────────────────────
@found_q:
        ; Y = opening quote position. Find closing quote, trim spaces.
        iny                     ; skip opening quote
        sty @fn_start
@scan_q:
        lda fl_buf,y
        beq @fn_found_end
        cmp #'"'
        beq @fn_found_end
        iny
        bne @scan_q
@fn_found_end:
        sty @fn_close

        ; Trim trailing spaces from filename
        dey
@trim:  cpy @fn_start
        bcc @trim_done
        lda fl_buf,y
        cmp #' '
        bne @trim_done
        dey
        bne @trim
@trim_done:
        iny
        sty @fn_trimmed_end

        ; Output: l "filename
        puts str_dir_l          ; "l "
        lda #'"'
        jsr io_putc

        ldx @fn_start
@fname: cpx @fn_trimmed_end
        bcs @fname_done
        lda fl_buf,x
        jsr @putc_x
        inx
        bne @fname
@fname_done:

        ; Find type after closing quote
        ldy @fn_close
        lda fl_buf,y
        beq @close_q
        iny
@skip_spc:
        lda fl_buf,y
        beq @close_q
        cmp #' '
        bne @got_type
        iny
        bne @skip_spc

@got_type:
        ; A = first char of type (PETSCII)
        pha
        lda #','
        jsr io_putc
        pla
        jsr io_putc

@close_q:
        lda #'"'
        jsr io_putc

        jsr @blocks_out         ; "; N blocks"
        jsr log_close

@check_stop:
        jsr io_kbhit            ; A = keys waiting (Z is ldx #0's)
        tay
        jeq @entry
.ifndef PLATFORM_DIR_BUFFER
        KCALL CLRCHN            ; GETIN reads the keyboard again
.endif
        jsr io_getc
        cmp #CH_STOP
        beq @user_stop
.ifndef PLATFORM_DIR_BUFFER
        ldx #DIR_LFN            ; any other key is dropped: on with the
        KCALL CHKIN             ; listing (the drive resumes on TALK)
.endif
        jmp @entry
@user_stop:

        puts str_dir_brk
        jsr newline

@done:
.ifndef PLATFORM_DIR_BUFFER
        KCALL CLRCHN
@close: lda #DIR_LFN            ; no file left open (an OPEN or CHKIN
        KCALL CLOSE             ; error too: the KERNAL keeps the entry)
.endif
@err:
        rts

; Helper: A := the listing's next byte (Z from it).  At its end (or a
; read error) it does not return: its return address is dropped and
; @done ends the listing — every call is from list_directory's own
; level.  Clobbers X, Y.
.ifndef PLATFORM_DIR_BUFFER
@rd:    lda @eof                ; the last byte came with EOI (or an
        bne @rd_end             ; error): the end
        KCALL CHRIN
        pha
        KCALL READST
        sta @eof
        and #$BF                ; an error bit (not EOI): no byte
        bne @rd_err
        pla
        rts
@rd_err:
        pla
.else
@rd:    lda disk_ptr+1          ; the end of the loaded data?
        cmp @end_hi
        bcc @rd_ok
        bne @rd_end
        lda disk_ptr
        cmp @end_lo
        bcs @rd_end
@rd_ok: ldy #0
        FAR_LDA disk_ptr
        pha
        inc disk_ptr
        bne :+
        inc disk_ptr+1
:       pla
        rts
.endif
@rd_end:
        pla                     ; the caller's return address
        pla
        jmp @done

; Helper: print char in A inverted: io_putc, then bit 7 set on the
; cell it wrote — io_putc leaves _io_scr on the row and Y = IO_CX.
; Both helpers keep X.
@putc_inv:
        jsr @putc_x
        dey
        SCR_LDA _io_scr
        ora #$80
        SCR_STA _io_scr, rts

@putc_x:
        stx @fn_tmp
        jsr io_putc
        ldx @fn_tmp
        rts

; Helper: "; N blocks", N = @blocks.
@blocks_out:
        puts str_semi_sp
@blocks_num:
        lda @blocks
        ldx @blocks+1
        jsr io_putdec
        puts str_blk_suf
        rts

        .segment "BSS"          ; CODE stays read-only
@is_first:       .res 1
@blocks:         .res 2
@textlen:        .res 1
.ifndef PLATFORM_DIR_BUFFER
@eof:            .res 1         ; READST after the last CHRIN
.else
@end_lo:         .res 1
@end_hi:         .res 1
.endif
@fn_start:       .res 1
@fn_close:       .res 1
@fn_trimmed_end: .res 1
@fn_tmp:         .res 1
        .segment "CODE"

.endproc

; ═════════════════════════════════════════════════════════
; disk_load_prg
;   A/X = addr (0: the file's own header address), fs_key = the name
;   and the unit.  Returns end address in A/X (0 on error), _io_tmp =
;   start address.
;
;   With addr = 0 the header is read first on the stream (two
;   fs_getc, a third that must bring a byte), so the start is known;
;   then KERNAL LOAD with SA=0 puts the file there.  A file with no
;   byte after its header is an error (LOAD would wait for data
;   forever).
; ═════════════════════════════════════════════════════════
.ifndef PLATFORM_DISK_ACC
.proc disk_load_prg
        sta _io_tmp             ; save addr lo
        stx _io_tmp+1           ; save addr hi
        ora _io_tmp+1
        bne @set_lfs
        ; No address: the header on the stream
        lda #'r'
        ldx #'p'
        jsr fs_open
        bcs @hdr_err            ; device not present
        jsr fs_getc
        sta _io_tmp
        jsr fs_getc
        sta _io_tmp+1
        jsr fs_getc             ; X = 0: a byte after the header
        txa
        pha
        jsr fs_close            ; (the drive's word into fl_buf)
        pla
        beq @set_lfs
@hdr_err:
        lda #0                  ; no LOAD, LFN 1 never opened: end = 0,
        tax                     ;   fl_buf the stream's status
        rts

@set_lfs:
        ; SETNAM the name, SETLFS 1,unit,0 — load to the X/Y address
        ldy #$FF
@len:   iny
        lda fs_key+2,y
        bne @len
        tya                     ; A = length
        ldx #<(fs_key+2)
        ldy #>(fs_key+2)
        KCALL SETNAM
        lda #1
        ldy #0
        jsr _setlfs
        lda #0                  ; 0 = LOAD (not VERIFY)
        ldx _io_tmp             ; dest lo
        ldy _io_tmp+1           ; dest hi
        KCALL LOAD
        bcc @ok
@error: ldx #0                  ; error: end = 0
        ldy #0
@ok:    ; X/Y = end address (0 on error)
        txa
        pha
        tya
        pha
        lda #1
        KCALL CLOSE
        jsr floppy_read_status  ; the drive's word into fl_buf
        pla
        tax                     ; end hi
        pla                     ; end lo
        rts
.endproc
.endif
; ═════════════════════════════════════════════════════════
; disk_read_prg — the file "<name>,p,r" (or the name's own type) on the
; stream, every byte, a PRG's header's two first, handed to the byte
; routine A/X (C=1 from it stops the read) until fs_getc ends.  fs_key
; = the name.  Out: A = 0 the file read or stopped, 1 the drive failed
; (fs_close: a read error or a status other than 0x); X = 0; fl_buf
; the drive's status; fs_type the file's type.  The REPL's `D`
; (repl.s dat_byte) — and on the c128 (C8b) disk_load_prg itself, with
; repl.s's ld_byte.
; ═════════════════════════════════════════════════════════
.proc disk_read_prg
        sta callback
        stx callback+1
        lda #'r'
        ldx #'p'
        jsr fs_open
        bcs @r                  ; A = 1, X = 0
        jmp _rd_loop
@r:     rts
.endproc
.ifdef PLATFORM_DISK_ACC
disk_load_prg = disk_read_prg
.endif

; ═════════════════════════════════════════════════════════
; _seq_open — the SEQ entries' start: the callback (A/X) saved, then
; "<name>,s,<mode>" opened (fs_open).
;   In:  A/X = callback, Y = mode ('r'/'w').  Out: as fs_open.
; _callback — call it with A as its argument.
; _seq_count — count the byte in A: disk_seq_bytes + 1, and
;        disk_seq_lines + 1 for a CR.  Keeps A, X, Y.
; ═════════════════════════════════════════════════════════
_seq_open:
        sta callback
        stx callback+1
        tya
        ldx #'s'
        jmp fs_open

_callback:
        jmp (callback)

; _rd_loop — an open read stream to its end: each byte to the callback
; in A, until fs_getc ends (the file's end, a read error) or the
; callback answers C = 1; then fs_close (its A, X, Z).  disk_load_seq's
; and the c128's disk_load_prg's.
_rd_loop:
        jsr fs_getc
        inx
        beq @end
        jsr _callback           ; C = 0: go on
        bcc _rd_loop
@end:   jmp fs_close

_seq_count:
        inc disk_seq_bytes
        bne :+
        inc disk_seq_bytes+1
:       cmp #$0D
        bne @r
        inc disk_seq_lines
        bne @r
        inc disk_seq_lines+1
@r:     rts

; ═════════════════════════════════════════════════════════
; disk_load_seq(insert_fn) — fs_key = the name
;   A/X = insert_fn: each byte of the file in A; it answers C = 0 to
;   go on, C = 1 to stop the load there
;   Returns A = 0 on success, A = 1 on an open or read error, a status
;   other than 0x, or an empty file; X = 0
; ═════════════════════════════════════════════════════════
.proc disk_load_seq
        ldy #'r'
        jsr _seq_open
        bcs @r                  ; A = 1, X = 0
        jsr _rd_loop            ; A = 1: an error
        bne @r
        lda disk_seq_bytes      ; an empty file is an error
        ora disk_seq_bytes+1
        cmp #1                  ; C = 1: a byte came
        lda #0                  ; success (X = 0)
        bcs @r
        lda #1                  ; empty: A = 1
@r:     rts
.endproc

; ═════════════════════════════════════════════════════════
; disk_save_seq(read_fn) — fs_key = the name
;   A/X = read_fn: returns byte in A with X = 0, or X = $FF for EOF
;   Returns A = 0 on success, A = 1 if the OPEN failed or the drive
;   refused the file; X = 0
; ═════════════════════════════════════════════════════════
.proc disk_save_seq
        ldy #'w'
        jsr _seq_open
        bcs @r                  ; A = 1, X = 0
@write: jsr _callback
        cpx #$FF
        beq @end                ; EOF: A = 0 unless the drive refused
        jsr fs_put
        jmp @write
@end:   jmp fs_close
@r:     rts
.endproc

; ═════════════════════════════════════════════════════════
; disk_save_prg
;   A/X = size; fs_key = the name and the unit
;   _io_tmp  = start address (ZP, set by caller: on m65 the far pointer
;   whole — repl.s's `s` FAR_USER, asm_src.s's .out the file's bank)
;   Returns A=0 on success, A=1 on error
;
;   The stream with ",p,w" (fs_open: "@:" save-with-replace), the
;   2-byte load address header (little-endian) — a PRG's alone: a name
;   that ends ",s" / ",u" is its bytes and no header (fs_type) —, then
;   the payload.
; ═════════════════════════════════════════════════════════
.proc disk_save_prg
        sta @size_lo
        stx @size_hi
        lda #'w'
        ldx #'p'
        jsr fs_open
        bcs @r                  ; A = 1, X = 0: fl_buf = status
        lda fs_type             ; the load address: a PRG's alone
        cmp #'p'
        bne @test
        lda _io_tmp
        jsr fs_put
        lda _io_tmp+1
        jsr fs_put

        ; Write payload: size bytes from _io_tmp (c128: from the byte
        ; routine in callback, repl.s sv_byte, C8b)
        jmp @test
.ifndef PLATFORM_DISK_ACC
@lp:    ldy #0
        FAR_LDA _io_tmp
.else
@lp:    jsr _callback           ; A = the next byte
.endif
        jsr fs_put
.ifndef PLATFORM_DISK_ACC
        ; advance _io_tmp
        inc _io_tmp
        bne :+
        inc _io_tmp+1
:
.endif
        ; decrement size
        lda @size_lo
        bne :+
        dec @size_hi
:       dec @size_lo
@test:  lda @size_lo
        ora @size_hi
        bne @lp
        jmp fs_close            ; A = 0 unless the drive refused
@r:     rts

        .segment "BSS"      ; CODE stays read-only
@size_lo: .res 1
@size_hi: .res 1
        .segment "CODE"
.endproc
