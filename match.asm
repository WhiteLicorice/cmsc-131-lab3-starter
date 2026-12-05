;
; match.asm - line_matches, substring search with case folding and word
; boundaries. Callable from C.
;
; Implements exact and ASCII case-insensitive substring search.
; Whole-word boundaries are still pending; whole is not used yet.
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

_line_matches:
        enter   0,0

        push    ebx
        push    esi
        push    edi
        cld

        ; EDX holds the last start that leaves room for the entire pattern.
        mov     edx, [ebp+12]
        sub     edx, [ebp+20]
        xor     ebx, ebx               ; candidate start offset

.next_candidate:
        ; A signed bound also rejects a pattern longer than the line.
        cmp     ebx, edx
        jg      .not_found

        ; CMPSB advances both pointers, so reset them for each candidate.
        mov     esi, [ebp+8]
        add     esi, ebx
        mov     edi, [ebp+16]
        mov     ecx, [ebp+20]

        cmp     dword [ebp+24], 0

        jne     .fold_candidate

        ; With zero bytes, REPE does nothing. Set ZF for the empty match.
        test    ecx, ecx
        repe    cmpsb
        je      .found

        jmp     .advance_candidate

.fold_candidate:
        ; An empty pattern matches without reading either buffer.
        test    ecx, ecx

        jz      .found

.fold_compare:
        mov     al, [esi]

        mov     ah, [edi]

        ; Fold only ASCII uppercase letters, keeping source bytes intact.
        cmp     al, 'A'

        jb      .line_folded

        cmp     al, 'Z'

        ja      .line_folded

        add     al, 32

.line_folded:
        cmp     ah, 'A'

        jb      .pattern_folded

        cmp     ah, 'Z'

        ja      .pattern_folded

        add     ah, 32

.pattern_folded:
        cmp     al, ah

        jne     .advance_candidate

        inc     esi

        inc     edi

        dec     ecx

        jnz     .fold_compare

        jmp     .found

.advance_candidate:
        inc     ebx
        jmp     .next_candidate

.found:
        mov     eax, 1
        jmp     .done

.not_found:
        xor     eax, eax

.done:
        pop     edi
        pop     esi
        pop     ebx

        leave
        ret
