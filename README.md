# nasmake

Snake written in x86-64 assembly (NASM) for Linux, made during Hack Week 2026.

The game over screen has been inspired by Wolfenstein 3D (refer to Fabien Sanglard's [article](https://fabiensanglard.net/fizzlefade/)).

https://github.com/user-attachments/assets/23aa0af6-7f4e-41f8-9827-0992d71fc59b

*Run the game, eat, hit a wall!*

There is no libc, only `ioctl` with termios to put the terminal in raw mode, `read` for the keyboard, `write` for the output and `nanosleep` for the game speed.
Everything on screen is drawn with ANSI escape codes.

## Coming next...
- [ ] restart the game when the game is over (r)
- [ ] ability to go through a wall when a certain amount of points is reached
- [ ] "eat animation" if next cell has food
- [ ] reaching certain amount of points grant a new life
- [ ] save / restore the state of the game

## Build

You need `nasm`, `ld` (binutils) and `make`.

```sh
make          # build
make run      # build if needed, then start the game
make clean    # remove the object file and the binary
```

The terminal must be at least 124 columns wide and 32 rows high.

## How to play

- Arrow keys: move
- `q`: quit

Eat the food `()` to grow. Food does not stay forever: if you are too slow, it disappears and shows up somewhere else. Hitting a wall or yourself ends the game.

## License

GPL-2.0. See [LICENSE](LICENSE).
