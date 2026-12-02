NAME    = snake
SRC     = $(NAME).asm
OBJ     = $(NAME).o

ASM     = nasm
ASFLAGS = -f elf64
LD      = ld

.PHONY: all run clean

all: $(NAME)

$(NAME): $(OBJ)
	$(LD) $(OBJ) -o $@

$(OBJ): $(SRC)
	$(ASM) $(ASFLAGS) $(SRC) -o $@

run: $(NAME)
	./$(NAME)

clean:
	rm -f $(OBJ) $(NAME)
