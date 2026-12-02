;
; args.asm - parse_args, the command line to a flag set, a pattern, and a
; file name. Callable from C.
;
; The contract, from driver.c:
;
;       struct args *out            [ebp+16]
;       char **argv                 [ebp+12]
;       int argc                    [ebp+8]
;
;       int parse_args(int argc, char **argv, struct args *out)
;
;       struct args { int flags; char *pattern; char *path; };
;                     +0         +4             +8
;
;       FLAG_N = 1, FLAG_C = 2, FLAG_V = 4, FLAG_I = 8, FLAG_W = 16
;
; Fill out and return 0. Return -1 when the pattern or the file is missing,
; or when a third positional token appears. Return the offending character,
; as a positive number, on an unknown flag. The driver prints it.
;
; Requirements from the manual:
;
;   * A token whose first byte is '-' and whose second byte is not NUL is a
;     flag group, wherever it appears. -nvi is -n -v -i. "-" alone is not a
;     flag group.
;   * Every other token is positional. The first is the pattern, the second
;     is the file.
;   * Keep the flag characters in a table, in bit order, and find each one
;     with scasb. The bit is 1 shifted left by the table index. A chain of
;     cmp/je is the structure the rubric marks down.
;   * Set cld explicitly. scasb honours the direction flag.
;   * Preserve ebx, esi, edi, and ebp. Return in eax.
;   * No calls into the C standard library.
;

; Windows C puts a leading underscore on every exported name. Linux C does
; not. The Makefile passes -d ELF_TYPE on Linux. This block then respells
; the names below to match. asm_io.inc does the same for _asm_main in the
; bootcamp blocks. Leave this block alone.
%ifdef ELF_TYPE
  %define _parse_args parse_args
  section .note.GNU-stack noalloc noexec nowrite progbits
%endif

%ifdef ELF_TYPE
segment .rodata
%else
segment .rdata
%endif
; Flag table, in bit order: 'n' = bit 0 (FLAG_N) ... 'w' = bit 4 (FLAG_W).
; Adding a flag means adding a byte here.
flag_chars: db "ncviw"
flag_count: equ $ - flag_chars          ; number of flags in the table (5)

segment .text
        global  _parse_args

; int parse_args(int argc, char **argv, struct args *out)
;   Loops over argv, sets flag bits, saves the pattern and the file.
;   Returns 0 ok, -1 usage error, or the unknown flag char.
;
; Registers:
;   ebx = index of the current argv token
;   edx = argv
;   esi = pointer into the current token
;   edi = out (struct args)
_parse_args:
        enter   0,0                     ; set up the stack frame
        push    ebx                     ; save callee-saved registers
        push    esi
        push    edi
        cld                             ; scasb must move edi upward

        ; Clear the output struct
        mov     edi, [ebp+16]           ; edi = out
        xor     eax, eax                ; eax = 0
        mov     [edi], eax              ; flags = 0
        mov     [edi+4], eax            ; pattern = NULL
        mov     [edi+8], eax            ; path = NULL

        mov     edx, [ebp+12]           ; edx = argv
        mov     ebx, 1                  ; start at argv[1], skip the program name

; Loop over each token in argv
.next_arg:
        cmp     ebx, [ebp+8]            ; ebx >= argc?
        jge     .check_positionals      ; yes: no more tokens
        mov     esi, [edx+ebx*4]        ; esi = argv[ebx]
        inc     ebx                     ; move to the next token for later
        cmp     byte [esi], '-'         ; first byte is '-'?
        jne     .positional             ; no: pattern or file
        cmp     byte [esi+1], 0         ; second byte is NUL? (a lone "-")
        je      .positional             ; yes: "-" alone is positional
        inc     esi                     ; skip the '-', esi = first flag char

; Loop over each flag character in the token (so -nvi works)
.next_flag:
        movzx   eax, byte [esi]         ; eax = current flag char (zero-extended)
        test    eax, eax                ; end of the token?
        jz      .next_arg               ; yes: go to the next token
        mov     edi, flag_chars         ; edi = the flag table
        mov     ecx, flag_count         ; ecx = how many bytes to scan
        repne scasb                     ; scan table for al, stop on a hit
        jne     .done                   ; no hit: eax is the unknown flag char

        ; ecx was also decremented for the hit, so index = flag_count - ecx - 1
        neg     ecx                     ; ecx = -ecx
        add     ecx, flag_count - 1     ; ecx = table index of the flag
        mov     eax, 1
        shl     eax, cl                 ; eax = 1 << index (the flag's bit)
        mov     edi, [ebp+16]           ; edi = out (scasb moved it)
        or      [edi], eax              ; set the bit in flags
        inc     esi                     ; next flag char in this token
        jmp     .next_flag

; Token is not a flag group: it is the pattern or the file
.positional:
        cmp     dword [edi+4], 0        ; pattern still empty?
        je      .save_pattern           ; yes: this token is the pattern
        cmp     dword [edi+8], 0        ; path still empty?
        jne     .bad_positionals        ; no: third positional, usage error
        mov     [edi+8], esi            ; path = this token
        jmp     .next_arg

.save_pattern:
        mov     [edi+4], esi            ; pattern = this token
        jmp     .next_arg

; All tokens read: both the pattern and the file must be present
.check_positionals:
        cmp     dword [edi+8], 0        ; path set? (it implies pattern is set)
        je      .bad_positionals        ; no: a positional is missing
        xor     eax, eax                ; return 0 (success)
        jmp     .done

.bad_positionals:
        mov     eax, -1                 ; return -1 (usage error)

.done:
        pop     edi                     ; restore callee-saved registers
        pop     esi
        pop     ebx
        leave                           ; tear down the stack frame
        ret
