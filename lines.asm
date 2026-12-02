;
; lines.asm - index_lines, a file buffer to a list of lines. Callable from C.
;
;
; The contract, from driver.c:
;
;       int max                     [ebp+20]
;       struct line *out            [ebp+16]
;       int len                     [ebp+12]
;       char *buf                   [ebp+8]
;
;       struct line { int offset; int length; };
;
; Fill out with one entry per line and return the number of entries
; written. The capacity is a hard limit: stop when out is full and return
; what you wrote. max == 0 writes nothing and returns 0.
;
; Requirements from the manual:
;
;   * A line's length EXCLUDES its trailing newline.
;   * A file with no trailing newline still indexes its last line.
;   * An empty file (len == 0) has zero lines.
;   * Preserve ebx, esi, edi, and ebp. Return the count in eax.
;   * No calls into the C standard library.
;
; The manual calls this "buffer to line index". Walk the buffer, find the
; newlines yourself, and record where each line starts and how long it
; is. The driver reads the file into one buffer and uses your index to
; treat it as a list of lines.
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _index_lines index_lines
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

segment .text
        global  _index_lines

; int index_lines(char *buf, int len, struct line *out, int max)
;   Finds each line in buf and writes its start offset and length to out.
;   Stops when out is full. Returns the number of lines written.
;
; Registers:
;   esi = buf
;   edi = out
;   ebx = max
;   ecx = i, the current byte index
;   edx = start, where the current line begins
;   eax = count of lines written
_index_lines:
        enter   0,0                     ; set up the stack frame
        push    ebx                     ; save callee-saved registers
        push    esi
        push    edi

        mov     esi, [ebp+8]            ; esi = buf
        mov     edi, [ebp+16]           ; edi = out
        mov     ebx, [ebp+20]           ; ebx = max (room in out)

        xor     ecx, ecx                ; i = 0
        xor     edx, edx                ; start = 0
        xor     eax, eax                ; count = 0

; Loop over every byte in buf, looking for newlines
scan:
        cmp     ecx, [ebp+12]           ; i >= len?
        jge     tail                    ; yes: buffer finished
        cmp     byte [esi+ecx], 0x0A    ; buf[i] is a newline?
        jne     next                    ; no: look at the next byte

        ; Newline found: save the line [start, i)
        cmp     eax, ebx                ; count >= max?
        jge     done                    ; yes: out is full, stop
        mov     [edi+eax*8], edx        ; out[count].offset = start
        mov     [edi+eax*8+4], ecx      ; out[count].length = i ...
        sub     [edi+eax*8+4], edx      ; ... - start (newline not counted)
        inc     eax                     ; count++
        lea     edx, [ecx+1]            ; start = i + 1 (byte after the newline)
next:
        inc     ecx                     ; i++
        jmp     scan

; Last line with no trailing newline: save [start, len) if it is not empty
tail:
        cmp     edx, ecx                ; start >= len? (nothing left over)
        jge     done                    ; yes: no extra line
        cmp     eax, ebx                ; count >= max?
        jge     done                    ; yes: out is full, stop
        mov     [edi+eax*8], edx        ; out[count].offset = start
        mov     [edi+eax*8+4], ecx      ; out[count].length = len ...
        sub     [edi+eax*8+4], edx      ; ... - start
        inc     eax                     ; count++

done:
        pop     edi                     ; restore callee-saved registers
        pop     esi
        pop     ebx
        leave                           ; tear down the stack frame
        ret                             ; eax = count
