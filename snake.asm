; SPDX-License-Identifier: GPL-2.0-only
; Copyright (C) 2026 Marco Crivellari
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
default     abs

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
%define     CELLS           (W*H)     ; cells
%define     BORDER_ROW      5
%define     BORDER_COL      25

%define     DIR_UP          0
%define     DIR_RIGHT       1
%define     DIR_DOWN        2
%define     DIR_LEFT        3

; specific for snake
%define     START_X         7
%define     START_Y         (H / 2)
%define     TAIL_CELL       (START_Y * W + START_X - 2)

; Score position
%define     SCORE_ROW       4
%define     SCORE_COL       25

; Food countdown
%define     FOOD_CNTDOWN_ROW       4
%define     FOOD_CNTDOWN_COL       40

; Help position
%define     HELP_ROW        2
%define     HELP_COL        (W/2 + 18)

; Score based tick: every 5 levels, tick decrease of
; TICK_DEC ms. It can be adjusted easily to decrease at
; every eating fruit :-)
%define     TICK_MAX        200000000   ; 200 ms
%define     TICK_MIN        60000000    ;  60 ms
%define     TICK_DEC        15000000    ;  15 ms
%define     TICK_LEVELS     5

; Food related
%define     FOOD_WAIT_TICK  8
%define     FOOD_TICK_QUOTA 50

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

; https://fabiensanglard.net/fizzlefade/
; Refer to "Linear-feedback shift register" (Wikipedia)
; Fizzle constant
%define     TCFLSH          0x540B
%define     PX_W            (W * 4)     ; 2 ch for cell with 2 px for char
%define     PX_H            (H * 2)     ; 2 px for row
; Grow at the same speed if W/H are changed
%define     FIZZ_BATCH      ((PX_W*PX_H)/225)  ; px per frame
%define     FIZZ_YBITS      6
%define     FIZZ_COLS       (W * 2)     ; chars per row
%define     FIZZ_TAPS       0x2803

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
s_cls:          db      27,"[2J"
s_cls_len       equ     $ - s_cls

s_grid_tb:      times   7+(W*2) db "#"
s_grid_tb_len   equ     $ - s_grid_tb
s_grid_lr:      db      "#"
s_grid_lr_len   equ     $ - s_grid_lr

s_food:         db      "()"
s_food_len      equ     $ - s_food

s_snake_init:   db      "[][][]"
s_snake_init_len   equ     $ - s_snake_init
s_body:         db      "[]"
s_body_len      equ     $ - s_body
s_empty:        db      "  "
s_empty_len     equ     $ - s_empty
; Snake head, with direction
head_tab:       db      '/\', '[>', '\/', '<]'

s_score:        db      "Score: "
s_score_len     equ     $ - s_score

s_help:         db      "Use arrow keys to change direction. q (quit) or r (restart)"
s_help_len      equ     $ - s_help

s_food_cntdwn:  db      "Food disappear in: "
s_food_cntdwn_len  equ  $ - s_food_cntdwn
s_no_food:      db      "-"
s_no_food_len   equ     $ - s_no_food
s_pad:          db      "    "
s_pad_len       equ     $ - s_pad

; Used to determine the direction: UP, RIGH, DOWN, LEFT
dx_tab:         db      0, 1, 0, -1
dy_tab:         db      -1, 0, 1, 0
arrow_to_dir:   db      DIR_UP, DIR_DOWN, DIR_RIGHT, DIR_LEFT

s_dot:          db      "."
s_dot_len       equ     $ - s_dot

; Game over, YOU LOST!
s_red:          db      27,"[31m"
s_red_len       equ     $ - s_red
s_game_over:    db      27,"[0m",27,"[1;97;41m  GAME OVER - press q (quit) or r (restart)  ",27,"[0m"
s_game_over_len equ     $ - s_game_over

fizz_glyphs:
        db      0x20, 0x20, 0x20        ;  0  0000  (unused)
        db      0xE2, 0x96, 0x98        ;  1  0001  U+2598  top left
        db      0xE2, 0x96, 0x9D        ;  2  0010  U+259D  top right
        db      0xE2, 0x96, 0x80        ;  3  0011  U+2580  upper half
        db      0xE2, 0x96, 0x96        ;  4  0100  U+2596  bottom left
        db      0xE2, 0x96, 0x8C        ;  5  0101  U+258C  left half
        db      0xE2, 0x96, 0x9E        ;  6  0110  U+259E  top right + bottom left
        db      0xE2, 0x96, 0x9B        ;  7  0111  U+259B  all but bottom right
        db      0xE2, 0x96, 0x97        ;  8  1000  U+2597  bottom right
        db      0xE2, 0x96, 0x9A        ;  9  1001  U+259A  top left + bottom right
        db      0xE2, 0x96, 0x90        ; 10  1010  U+2590  right half
        db      0xE2, 0x96, 0x9C        ; 11  1011  U+259C  all but bottom left
        db      0xE2, 0x96, 0x84        ; 12  1100  U+2584  lower half
        db      0xE2, 0x96, 0x99        ; 13  1101  U+2599  all but top right
        db      0xE2, 0x96, 0x9F        ; 14  1110  U+259F  all but top left
        db      0xE2, 0x96, 0x88        ; 15  1111  U+2588  full block

fizz_ts:        dq      0, 16000000     ; 16 ms per frame
wait_ts:        dq      0, 50000000

section .bss

orig_tio_conf:  resb    TERMIOS_SIZE
raw_tio_conf:   resb    TERMIOS_SIZE

seed:           resq    1
; out_buf is stored in r15
out_buf:        resb    2048    ; TODO better check if there is space left

board:          resb    CELLS   ; 3 states: free=0, snake=1, food=2
snake:          resw    CELLS
head_idx:       resd    1       ; head / tail position of snake
tail_idx:       resd    1
head_x:         resd    1
head_y:         resd    1
score:          resd    1
dir_queue:      resd    1       ; [ curr ][ 0xFF ][ 0xFF ][ 0xFF ]
length:         resd    1
food_idx:       resd    1
food_timer:     resd    1
in_buf:         resb    32
fizzle_px:      resb    FIZZ_COLS*H     ; "square" for chars

section .text
global _start

; IMPORTANT: never use r15d as it hold the out_buf pointer

_start:
        mov         r15d, out_buf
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

        ; Used with food randomization (xorshift)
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

game:
        call        init_game
game_loop:
        call        read_input
        call        step
        call        spawn_food
        call        flush
        call        sleep

        jmp         game_loop

; rax: tick duration in ns, based on level (score)
tick_ns:
        mov         eax, [score]
        xor         edx, edx
        ; Get the level based on the score
        mov         ecx, TICK_LEVELS
        div         ecx
        imul        rax, rax, TICK_DEC
        ; Tick must be between max and min
        mov         edx, TICK_MAX
        sub         rdx, rax
        mov         eax, TICK_MIN
        cmp         rdx, rax
        cmovl       rdx, rax
        mov         rax, rdx
        ret

sleep:
        call        tick_ns
        ; tv_sec = 0, tv_nsec = edx (pushed in reverse order)
        push        rax
        push        0
        mov         eax, SYS_NANOSLEEP
        mov         rdi, rsp    ; tv_sec, tv_nsec
        xor         esi, esi
        syscall
        add         rsp, 16
        ret

; Clean the board, start a new game (reset every state)
init_game:
        ; clean the board
        xor         eax, eax
        mov         edi, board
        mov         ecx, CELLS
        rep         stosb

        mov dword   [head_x], START_X
        mov dword   [head_y], START_Y
        mov dword   [score], 0
        mov dword   [dir_queue], 0xffffff00 | DIR_RIGHT
        mov dword   [head_idx], 2
        mov dword   [tail_idx], 0
        mov dword   [length], 3 
        mov dword   [food_timer], 1
        mov dword   [food_idx], -1
        
        PRINT       s_cls

        call        print_score
        mov         edi, HELP_ROW
        mov         esi, HELP_COL
        call        goto_rc
        PRINT       s_help
        ; top side
        mov         edi, BORDER_ROW
        mov         esi, BORDER_COL
        call        goto_rc
        PRINT       s_grid_tb
        ; left / right sides
        mov         ebx, BORDER_ROW + 1
.side:  mov         edi, ebx
        mov         esi, BORDER_COL
        call        goto_rc
        PRINT       s_grid_lr ; left border
        mov         esi, BORDER_COL + W*2 + 1
        mov         edi, ebx
        call        goto_rc
        PRINT       s_grid_lr ; right border
        inc         ebx
        cmp         ebx, BORDER_ROW + H
        jbe         .side
        ; bottom side
        mov         edi, BORDER_ROW + H + 1
        mov         esi, BORDER_COL
        call        goto_rc
        PRINT       s_grid_tb

        ; That's snake!
        mov         rax, TAIL_CELL | ((TAIL_CELL+1) << 16) | ((TAIL_CELL+2) << 32)
        mov         [snake], rax
        ; always snake, on the board
        mov dword   [board + TAIL_CELL], 0x00010101
        mov         edi, BORDER_ROW + 1 + START_Y
        mov         esi, BORDER_COL + 1 + (START_X - 2)*2
        call        goto_rc
        PRINT       s_snake_init
        call        spawn_food
        ret

spawn_food:
        dec dword   [food_timer]
        jnz         .done
        cmp dword   [food_idx], -1
        jz          .place_food
        ; food timer expired, remove from the board
        mov         eax, [food_idx]
        mov byte    [board + rax], 0
        call        goto_cell
        PRINT       s_empty
        ; reset index and wait FOOD_WAIT_TICK
        mov dword   [food_idx], -1
        mov dword   [food_timer], FOOD_WAIT_TICK
        jmp         .done
.place_food:
        call        xorshift64
        shr         rax, 32
        imul        rax, rax, CELLS
        shr         rax, 32
        mov         ecx, CELLS
.cell_loop:
        cmp byte    [board + rax], 0
        je          .found      ; empty cell, put the food here
        inc         eax
        cmp         eax, CELLS
        jb          .dont_reset
        xor         eax, eax    ; start from the beginning
.dont_reset:
        dec         ecx
        jnz         .cell_loop
        jmp         win
.found: mov byte    [board + rax], 2    ; food
        mov         [food_idx], eax
        mov dword   [food_timer], FOOD_TICK_QUOTA
        call        goto_cell
        PRINT       s_food
.done:
        call        print_food_cntdwn
        ret

quit:
        IOCTL       FD_IN, TCSETS, orig_tio_conf
        PRINT       s_reset
        call        flush
        xor         edi, edi
        mov         eax, SYS_EXIT
        syscall

flush:
; TODO the real return value should be checked: the write can be partial
        mov         eax, SYS_WRITE
        mov         edi, FD_OUT
        mov         esi, out_buf
        mov         rdx, r15
        sub         rdx, rsi
        syscall
        mov         r15, out_buf
        ret

no_tty:
        mov         edi, 1
        mov         eax, SYS_EXIT
        syscall

xorshift64:
        mov         rax, [seed]
        mov         rdx, rax
        shl         rdx, 13
        xor         rax, rdx
        mov         rdx, rax
        shr         rdx, 7
        xor         rax, rdx
        mov         rdx, rax
        shl         rdx, 17
        xor         rax, rdx
        mov         [seed], rax
        ret

put:
        push        rcx
        push        rdi
        push        rsi
        mov         rdi, r15
        mov         ecx, edx
        rep         movsb
        mov         r15, rdi
        pop         rsi
        pop         rdi
        pop         rcx
        ret

; eax = number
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
        mov         [r15], al
        inc         r15
        dec         ecx
        jnz         .emit
        ret

; edi = row, esi = column
; go to row,col (write ESC[edi;esiH)
goto_rc:
        mov         eax, edi
        mov word    [r15], 0x5b1b ; ESC[
        add         r15, 2
        call        put_num
        mov byte    [r15], ';'
        inc         r15
        mov         eax, esi
        call        put_num
        mov byte    [r15], 'H'
        inc         r15
        ret

print_score:
        mov         edi, SCORE_ROW
        mov         esi, SCORE_COL
        call        goto_rc
        PRINT       s_score
        mov         eax, [score]
        call        put_num 
        ret

print_food_cntdwn:
        mov         edi, FOOD_CNTDOWN_ROW
        mov         esi, FOOD_CNTDOWN_COL
        call        goto_rc
        PRINT       s_food_cntdwn
        cmp dword   [food_idx], -1
        je          .no_food
        call        tick_ns
        mov         ecx, [food_timer]
        imul        rax, rcx            ; round up, to don't lose precision
        add         rax, 100000000 - 1
        xor         edx, edx
        mov         ecx, 100000000
        div         rcx
        xor         edx, edx
        mov         ecx, 10
        div         ecx         ; eax = seconds, edx = tenths of a second
        push        rdx
        call        put_num
        mov byte    [r15], '.'
        inc         r15
        pop         rax
        add         al, '0'
        mov         [r15], al
        inc         r15
        mov byte    [r15], 's'
        inc         r15
        jmp         .pad
.no_food:
        PRINT       s_no_food
.pad:   PRINT       s_pad
        ret

; eax is the cell index where the cursor must be moved
goto_cell:
        xor         edx, edx
        mov         ecx, W
        div         ecx
        lea         edi, [eax + BORDER_ROW + 1]
        lea         esi, [edx*2 + BORDER_COL + 1]
        jmp         goto_rc

read_input:
        mov         eax, SYS_READ
        mov         edi, FD_IN
        mov         esi, in_buf
        mov         edx, 32
        syscall
        test        rax, rax
        jle         .done
        xor         ebx, ebx
.next:  cmp         rbx, rax
        jae         read_input
        movzx       ecx, byte [in_buf + rbx]
        inc         ebx
        cmp         cl, 'q'
        je          quit
        cmp         cl, 27 ; ESC
        jne         .next
        lea         edx, [rbx + 1]
        cmp         rdx, rax
        jae         .next
        cmp byte    [in_buf + rbx], '['
        jne         .next
        movzx       ecx, byte [in_buf + rbx + 1]
        add         ebx, 2
        sub         ecx, 'A'
        cmp         ecx, 3
        ja          .next
        movzx       ecx, byte [arrow_to_dir + rcx]
        mov         r8d, [dir_queue]
        and         r8d, 0x80808080               ; MSB of each byte set: full?
        jz          .next                         ; full!
        bsf         r8d, r8d                      ; take the first bit set
        shr         r8d, 3                        ; / 8, index in the queue
        movzx       edx, byte [dir_queue + r8 -1] ; current / actual direction
        xor         edx, ecx
        jz          .next                         ; same direction, skip
        cmp         edx, 2
        je          .next                         ; opposite direction, skip
        mov         [dir_queue + r8], cl
        jmp         .next
.done   ret

step:
        cmp byte   [dir_queue + 1], 0xff
        je         .same_dir                    ; same direction
        shr dword  [dir_queue], 8
        or dword   [dir_queue], 0xff000000
.same_dir:
        movzx      eax, byte [dir_queue]
        ; new head position
        movsx      ecx, byte [dx_tab + rax]
        movsx      edx, byte [dy_tab + rax]
        add        ecx, [head_x]
        add        edx, [head_y]
        ; are we heading into a wall??
        cmp        ecx, W
        jae        game_over    ; unsigned: -1 is bigger then W
        cmp        edx, H
        jae        game_over    ; same as above
        mov        [head_x], ecx
        mov        [head_y], edx
        ; we don't use r12 in other places...
        imul       r12d, edx, W
        ; r12 = (y*W + x) = new head cell!
        add        r12d, ecx
        ; cell is == food index, we found the food!
        cmp        r12d, [food_idx]
        jne        .remove_tail
        inc dword  [score]
        inc dword  [length]
        mov dword  [food_idx], -1
        mov dword  [food_timer], FOOD_WAIT_TICK
        call       print_score
        jmp        .keep_tail
.remove_tail:
        mov        eax, [tail_idx]
        movzx      eax, word [snake + rax*2]
        mov byte   [board + rax], 0
        call       goto_cell
        PRINT      s_empty
        mov        eax, [tail_idx]
        inc        eax
        cmp        eax, CELLS
        jb         .tail_ok
        xor        eax, eax
.tail_ok:
        mov        [tail_idx], eax
.keep_tail:
        ; Usually find yourself is good, but here results in a game over
        cmp byte   [board + r12], 1
        je         game_over
        mov        eax, [head_idx]
        movzx      eax, word [snake + rax*2]
        call       goto_cell
        PRINT      s_body
        mov        eax, [head_idx]
        inc        eax
        cmp        eax, CELLS
        jb         .head_ok
        xor        eax, eax
.head_ok:
        mov        [head_idx], eax
        mov        [snake + rax*2], r12w
        mov byte   [board + r12], 1
        mov        eax, r12d
        call       goto_cell
        movzx      eax, byte [dir_queue]
        lea        esi, [head_tab + rax*2]
        mov        edx, 2
        call       put
.done:
        ret

; More details on top (FIZZ* constants defiitions)
; WARN: never touch ebx, as it is the LFRS state
;       never touch r13d, used as frame counter
fizzle_fade:
        PRINT      s_red
        xor        r13d, r13d           ; pixel draw in this frame
        mov        ebx, 1               ; rndval
        xor        eax, eax
        xor        edx, edx
        call       fizzle_plot          ; (0,0), this is not plotted by Wolf.
.loop:  mov        eax, ebx
        and        eax, 1
        neg        eax
        and        eax, FIZZ_TAPS
        shr        ebx, 1
        xor        ebx, eax
        mov        eax, ebx
        shr        eax, FIZZ_YBITS      ; shift out y to get x
        mov        edx, ebx
        and        edx, (1 << FIZZ_YBITS) - 1   ; y
        cmp        eax, PX_W
        jae        .next
        cmp        edx, PX_H
        jae        .next
        call       fizzle_plot
        inc        r13d
        cmp        r13d, FIZZ_BATCH
        jb         .next
        xor        r13d, r13d
        call       flush                ; plot the partial data we have
        mov        eax, SYS_NANOSLEEP
        mov        edi, fizz_ts
        xor        esi, esi
        syscall
.next:  cmp        ebx, 1
        jne        .loop
        jmp        flush

; eax = x, edx = y
fizzle_plot:
        mov        ecx, eax
        and        ecx, 1
        mov        r8d, edx
        and        r8d, 1
        lea        ecx, [rcx + r8 * 2]  ; take the quadrant (0-3)
        mov        r8d, 1
        shl        r8d, cl              ; bit of the quadrant
        shr        eax, 1               ; col
        shr        edx, 1               ; row
        imul       r9d, edx, FIZZ_COLS
        add        r9d, eax
        or         [fizzle_px + r9], r8b
        movzx      r10d, byte [fizzle_px + r9]
        lea        edi, [edx + BORDER_ROW + 1]
        lea        esi, [eax + BORDER_COL + 1]
        call       goto_rc
        ; r10+r10*2 = r10*3 SIB index defines only 2,4,8.
        ; 3 because of 3 bytes characters (refer to the table)
        lea        rsi, [fizz_glyphs + r10 + r10*2]
        mov        edx, 3
        jmp        put

game_over:
        call       fizzle_fade
        mov        edi, BORDER_ROW + 1 + H/2
        mov        esi, BORDER_COL + 1 + W/2
        call       goto_rc
        PRINT      s_game_over
        call       flush
        IOCTL      FD_IN, TCFLSH, 0     ; ignore pressed key
.wait:  mov        eax, SYS_READ
        mov        edi, FD_IN
        mov        esi, in_buf
        mov        edx, 1
        syscall
        test       rax, rax
        jg         quit
        mov        eax, SYS_NANOSLEEP
        mov        edi, wait_ts
        xor        esi, esi
        syscall
        jmp        .wait

win:
        ; TODO you won message!
        jmp        quit
