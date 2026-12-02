;
; match.asm - line_matches, substring search with case folding and word
; boundaries. Callable from C.
;
;
; The contract, from driver.c:
;
;       int line_matches(char *line, int linelen,
;                        char *pat, int patlen,
;                        int fold, int whole)
;
; so on the stack after a cdecl call:
;       [ebp+8]  = line
;       [ebp+12] = linelen
;       [ebp+16] = pat
;       [ebp+20] = patlen
;       [ebp+24] = fold
;       [ebp+28] = whole
;
; Return 1 in eax if pat occurs in line, 0 otherwise.
;
; Requirements from the manual:
;
;   * Use the x86 string instructions for the inner comparison. repe cmpsb
;     at minimum. A mov/cmp loop does not satisfy the activity.
;   * fold: compare case-insensitively WITHOUT modifying the buffer. Fold
;     in a register at comparison time. This path cannot use repe cmpsb
;     (it compares raw bytes), so a folding loop for that path is expected.
;   * whole: a match counts only when the byte before the match and the
;     byte after it are both non-word characters or absent. A failed
;     word-boundary check does NOT end the search. Keep scanning.
;   * The search bound is linelen - patlen, not linelen. Compare it with a
;     signed jump. When patlen is larger than linelen the difference is
;     negative. An unsigned jump reads it as enormous, and the scan runs
;     off the line into memory the process does not own and faults. This
;     is the Block 5 lesson.
;   * An empty pattern matches at every position, as it does in grep. A
;     rep prefix with ecx = 0 executes nothing and leaves the flags as they
;     were, so set ZF yourself before repe cmpsb. A bottom-tested folding
;     loop needs its own guard.
;   * Set cld explicitly. The direction flag persists across calls and
;     assuming it is clear is how a routine that works alone breaks when
;     called after something else.
;   * Preserve ebx, esi, edi, and ebp. Return in eax.
;   * No calls into the C standard library.
;
; Word characters are A-Z, a-z, 0-9, and _.
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _line_matches line_matches
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

segment .text
        global  _line_matches

; int line_matches(char *line, int linelen, char *pat, int patlen,
;                  int fold, int whole)
;   Returns 1 if pat occurs in line, else 0.
;   fold  != 0: ignore case (compare without changing the buffer)
;   whole != 0: the match must be a whole word
;
; Registers:
;   ebx = line
;   edx = start, the position being tried
;   esi, edi, ecx = used by the compare (pattern, line, count)
;   [ebp-4] = last start = linelen - patlen
_line_matches:
        enter   4,0                     ; stack frame with 1 local
        pusha                           ; save all registers
        cld                             ; string ops must move upward

        mov     ebx, [ebp+8]            ; ebx = line
        mov     eax, [ebp+12]           ; eax = linelen
        sub     eax, [ebp+20]           ; eax = linelen - patlen
        jl      .nomatch                ; negative (signed): pat longer than line
        mov     [ebp-4], eax            ; last start = linelen - patlen

        xor     edx, edx                ; start = 0

; Loop over every start position, from 0 to last start
.scan:
        cmp     edx, [ebp-4]            ; start > last start?
        jg      .nomatch                ; yes (signed): tried every position
        mov     esi, [ebp+16]           ; esi = pat (compare moves it, so reset)
        lea     edi, [ebx+edx]          ; edi = line + start
        mov     ecx, [ebp+20]           ; ecx = patlen (compare uses it up)
        cmp     dword [ebp+24], 0       ; fold == 0?
        jne     .fold                   ; no: use the folding path

        ; Normal path: compare patlen bytes with repe cmpsb
        test    ecx, ecx                ; patlen = 0 sets ZF, so empty pat matches
        repe    cmpsb                   ; repeat while bytes are equal
        je      .matched                ; ZF = 1: all bytes were equal
        jmp     .next                   ; mismatch: try the next start

; Folding path: cmpsb compares raw bytes, so compare byte by byte,
; lowercasing in registers only. The buffer is never written.
.fold:
        test    ecx, ecx                ; patlen = 0?
        jz      .matched                ; yes: the loop below would read a byte

; Loop over each pattern byte
.fold_loop:
        lodsb                           ; al = pattern byte, esi++
        mov     ah, [edi]               ; ah = line byte
        inc     edi                     ; edi++
        cmp     al, 'A'                 ; below 'A'?
        jb      .al_done                ; yes: not uppercase
        cmp     al, 'Z'                 ; above 'Z'?
        ja      .al_done                ; yes: not uppercase
        add     al, 32                  ; uppercase to lowercase
.al_done:
        cmp     ah, 'A'                 ; same fold for the line byte
        jb      .ah_done
        cmp     ah, 'Z'
        ja      .ah_done
        add     ah, 32
.ah_done:
        cmp     al, ah                  ; folded bytes equal?
        jne     .next                   ; no: try the next start
        loop    .fold_loop              ; ecx--, repeat until ecx = 0
                                        ; all bytes equal: fall into .matched

; A match was found at edx. If -w, check the characters around it.
; Whole word = (start is 0 OR byte before is not a word char) AND
;              (match ends the line OR byte after is not a word char)
; A failed check does not stop the search: .next tries later starts.
.matched:
        cmp     dword [ebp+28], 0       ; whole == 0?
        je      .found                  ; yes: any match counts

        test    edx, edx                ; start = 0?
        jz      .check_after            ; yes: nothing before, this side passes
        mov     al, [ebx+edx-1]         ; al = byte before the match
        call    is_word
        jc      .next                   ; word char before: not a whole word

.check_after:
        mov     eax, edx
        add     eax, [ebp+20]           ; eax = start + patlen (just past match)
        cmp     eax, [ebp+12]           ; equals linelen?
        je      .found                  ; yes: match ends the line, this side passes
        mov     al, [ebx+eax]           ; al = byte after the match
        call    is_word
        jc      .next                   ; word char after: not a whole word

.found:
        popa                            ; restore registers
        mov     eax, 1                  ; return 1 (match)
        leave
        ret

.next:
        inc     edx                     ; start++
        jmp     .scan                   ; try the next position

.nomatch:
        popa                            ; restore registers
        mov     eax, 0                  ; return 0 (no match)
        leave
        ret

; is_word: sets CF = 1 if al is a word char (A-Z, a-z, 0-9, _), else CF = 0.
; Internal helper. Reads al only, changes only the flags.
is_word:
        cmp     al, '_'                 ; underscore?
        je      .yes
        cmp     al, '0'                 ; below '0'? not a word char
        jb      .no
        cmp     al, '9'                 ; '0'-'9'?
        jbe     .yes
        cmp     al, 'A'                 ; between '9' and 'A'? not a word char
        jb      .no
        cmp     al, 'Z'                 ; 'A'-'Z'?
        jbe     .yes
        cmp     al, 'a'                 ; between 'Z' and 'a'? not a word char
        jb      .no
        cmp     al, 'z'                 ; 'a'-'z'?
        jbe     .yes
.no:
        clc                             ; CF = 0: not a word char
        ret
.yes:
        stc                             ; CF = 1: word char
        ret
