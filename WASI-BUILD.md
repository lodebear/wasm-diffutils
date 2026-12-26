# WASI build

This branch builds `diff` and `cmp` from GNU diffutils 3.12 as WebAssembly
components for WASI Preview 2 (`wasm32-wasip2`), for the Lodebear sandbox. It is
upstream diffutils plus a small support layer in `wasi/`. No upstream source
file is changed.

## Toolchain

Set `WASI_SDK_PATH` to wasi-sdk 35. Check out `lodebear/wasi-libc` alongside
this repository and build its Preview 2 sysroot:

```sh
../wasi-libc/build-wasi-libc.sh
```

The sysroot defaults to `../wasi-libc/sysroot-wasip2`. Export an absolute
`WASI_SYSROOT` to use a different one.

A git checkout has no `configure` script. The first build fetches the pinned
gnulib submodule and runs `./bootstrap`, which needs the programs that
`bootstrap.conf` lists under `buildreq` (autoconf, automake, gettext, texinfo
and others). Delete `configure` to run this step again.

## Build

```sh
WASI_SDK_PATH=/path/to/wasi-sdk ./build-diffutils-wasi.sh
```

The results are `build-wasip2/src/diff` and `build-wasip2/src/cmp`. Other
settings:

| Variable | Default | Meaning |
| --- | --- | --- |
| `WASI_SYSROOT` | `../wasi-libc/sysroot-wasip2` | Preview 2 sysroot |
| `DIFFUTILS_BUILD_DIR` | `build-wasip2` | Out-of-tree build directory |
| `JOBS` | `8` | Parallel make jobs |
| `CFLAGS` | `-O2` | Compiler flags |

The configure step runs once per build directory. Delete the directory after
changing the toolchain, the compiler flags or the configure options.

## What is changed

- `wasi/include/`: `stdio.h` declares `popen()` and `pclose()`, which wasi-libc
  leaves out. `sys/wait.h` exists because wasi-libc does not install that
  header.
- `wasi/compat.c`: `popen()` and `pclose()`, which always fail. diff refers to
  them for `--paginate`.
- `wasi/config.site`: answers for configure tests that a cross build cannot
  run. It also leaves the name of the `pr` program empty, so that diff rejects
  `--paginate` with the message that upstream has for such a host. To measure a
  value, configure once with a `CC` script that replaces each linked program by
  a script that starts wasmtime, and pass the same triplet to `--build` and
  `--host`.
- The build script leaves out `diff3` and `sdiff`, and the gnulib replacement
  for `sigaction()`, which is for Windows. diff then uses `signal()`. It handles
  signals only while it prints colours on a terminal.
- diff leaves a failed sort of file names with `longjmp()`. The compiler flags
  turn this into WebAssembly exceptions.
- The stack is 1 MiB. The default of 64 KiB is too small for `diff -r`, which
  calls itself for each directory level.

## Runtime contract

The components import only standard WASI 0.2 interfaces: `wasi:cli`,
`wasi:io`, `wasi:clocks` and `wasi:filesystem`. They need:

- a host that supports WebAssembly exceptions, for diff;
- a host that supports `wasi:cli/exit.exit-with-code` for status 2 (trouble).
  Status 0 means equal and 1 means different;
- `/dev/null` from the host for command lines such as
  `diff -u /dev/null new.txt`.

Text is UTF-8 when the environment has no locale variables, and messages then
quote names with `‘` and `’`. `LC_ALL=C` selects single bytes and plain quotes.
No other character sets exist.

Not available in this build:

- `diff -l` (`--paginate`): a guest cannot start the `pr` program. diff stops
  with a message and status 2. Use `diff ... | pr`;
- `diff3` and `sdiff`: they start diff as a child process. `diff -y` prints two
  files side by side;
- `diff -r` on directory trees that are deeper than about 800 levels: the
  runtime stops the program, because its call stack is full;
- colours that depend on a terminal: `--color=auto` never prints colours.
  `--color=always` does;
- translated messages.

## Test

`wasi/test-diffutils-wasi.sh` runs both components under the wasmtime CLI in a
temporary directory. It checks the output formats, time stamps, labels, the
options that ignore white space, case and lines, colours, standard input,
`/dev/null`, binary files, two 5 MB files, directories, messages and exit
statuses.

```sh
WASMTIME=/path/to/wasmtime ./wasi/test-diffutils-wasi.sh
```
