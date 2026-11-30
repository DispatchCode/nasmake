; 
; Snake implementation in Assembly x64, no glibc
; 
; Assembly & link with:
;   nasm -f elf64 snake.asm -o snake.o
;   ld snake.o -o snake
;
; We just rely on syscalls and ASCI escape code
;
;   https://en.wikipedia.org/wiki/ANSI_escape_code
;

%define     FD_IN           0
%define     FD_OUT          1

%define     SYS_READ        0
%define     SYS_WRITE       1
%define     SYS_EXIT        60
%define     SYS_IOCTL       16
%define     SYS_NANOSLEEP   35
%define     SYS_GETRND      318

%define     W               60      ; field width
%define     H               30      ; field height
%define     CELLS           W*H     ; cells

%define     TCGETS          0x5401
%define     TCSETS          0x5402
%define     TCSETSF         0x5404
%define     TIOCGWINSZ      0x5413

;
; https://elixir.bootlin.com/linux/v7.4-rc2/source/include/uapi/asm-generic/termbits.h
;
;c_lflag bits
%define     ISIG            1
%define     ICANON          2
%define     ECHO            8
; offset in termios
%define     C_LFLAG         12
%define     C_CC            17
; c_cc characters
%define     VTIME           5
%define     VMIN            6
%define     TERMIOS_SIZE    36

;######################################
;           MACRO SECTION                
;######################################

%macro  PRINT 1
        mov     esi, %1
        mov     edx, %1_len
        call    put
%endmacro

%macro  IOCTL 3
        mov     eax, SYS_IOCTL
        mov     edi, %1
        mov     esi, %2
        mov     edx, %3
        syscall
%endmacro

;######################################
;       END MACRO SECTION
;######################################

section .rodata

s_init:         db      27,"[?1049h",27,"[?25l"
s_init_len      equ     $ - s_init
s_reset:        db      27,"[?25h",27,"[?1049l"
s_reset_len     equ     $ - s_reset

s_grid_tb:      db      "+"
                times   W*2 db "-"
                db      "+"
s_grid_tb_len   equ     $ - s_grid_tb
s_grid_lr:      db      "|"
s_grid_lr_len   equ     $ - s_grid_lr

section .bss

orig_tio_conf:  resb    TERMIOS_SIZE
raw_tio_conf:   resb    TERMIOS_SIZE

seed:           resq    1
out_buf:        resb    8192
out_len:        resq    1

section .text
global _start

_start:

        IOCTL       FD_IN, TCGETS, orig_tio_conf
        test        rax, rax
        js          no_tty
        ; raw mode (no echo, no block on read)
        mov         esi, orig_tio_conf
        mov         edi, raw_tio_conf
        mov         ecx, TERMIOS_SIZE
        rep         movsb
        ; canonical mode off, echo off, signa chars off
        and dword   [raw_tio_conf + C_LFLAG], ~(ICANON|ECHO|ISIG)
        ; avoid blocking on read and disable inter character timer
        mov byte    [raw_tio_conf + C_CC + VTIME], 0
        mov byte    [raw_tio_conf + C_CC + VMIN], 0
        IOCTL       FD_IN, TCSETS, raw_tio_conf

        rdtsc
        mov         [seed], eax
        mov         [seed + 4], edx
        mov         eax, SYS_GETRND
        mov         edi, seed
        mov         esi, 8
        xor         edx, edx
        syscall
        or  byte    [seed], 1

        PRINT       s_init

quit:
        IOCTL       FD_IN, TCSETS, orig_tio_conf
        PRINT       s_reset
        call        flush
        xor         edi, edi
        mov         eax, SYS_EXIT
        syscall

flush:
        mov         eax, SYS_WRITE
        mov         edi, FD_OUT
        mov         esi, out_buf
        mov         rdx, [out_len]
        syscall
        mov byte    [out_len], 0
        ret

no_tty:
        mov         edi, 1
        mov         eax, SYS_EXIT
        syscall

;##############################
;       UTILITIES            #
;##############################

put:
        push        rcx
        push        rdi
        push        rsi
        mov         edi, out_buf
        add         edi, [out_len]
        mov         ecx, edx
        add         [out_len], rcx
        rep         movsb
        pop         rsi
        pop         rdi
        pop         rcx
        ret

; eax = number, rdi = offset in out_buf
; The logic is: eax /=10, edx %= 10. As the numbers are in reverse order,
; the stack is used to push elements and pop them in the right order
put_num:
        mov         r8d, 10
        xor         ecx, ecx
.div:   xor         edx, edx
        div         r8d
        add         dl, '0'
        push        rdx
        inc         ecx
        test        eax, eax
        jnz         .div
.emit:  pop         rax
        mov         [out_buf + rdi], al
        inc         rdi
        dec         ecx
        jnz         .emit
        ret

; edi = row, esi = column
; go to row,col (write ESC[edi;esiH)
goto_rc:
        mov         eax, edi
        mov         rdi, [out_len]
        mov byte    [out_buf + rdi], 27 ; ESC
        mov byte    [out_buf + rdi + 1], '['
        add         rdi, 2
        call        put_num
        mov byte    [out_buf + rdi], ';'
        inc         rdi
        mov         eax, esi
        call        put_num
        mov byte    [out_buf + rdi], 'H'
        inc         rdi
        mov         [out_len], rdi
        ret
