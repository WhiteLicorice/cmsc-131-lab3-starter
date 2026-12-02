<!--no-pdf-->
# CMSC 131 Lab 3 Starter

[![lab3-checks](https://github.com/WhiteLicorice/cmsc-131-lab3-starter/actions/workflows/test.yml/badge.svg)](https://github.com/WhiteLicorice/cmsc-131-lab3-starter/actions/workflows/test.yml)

A grep clone whose correctness is agreement with `grep` itself, byte for byte. The manual is the assignment. This file is the repository's own notes.

## Layout

```text
Makefile            platform preamble and build rules
driver.c            provided: file reading, the line loop, and output
cdecl.h             provided: the cdecl macros for the C boundary
args.asm            yours
match.asm           yours
lines.asm           yours
fmt.asm             yours
run_tests.sh        provided: the correctness gate
contract_test.c     provided: the second pass, in C
contract_regs.asm   provided: register checks for contract_test
LICENSE             provided: the repository licence
tests/              provided: the test corpus
```

## What to Run

On Windows, run these commands in Git Bash, the shell from Block 1. In that
shell, `make` is your alias for `mingw32-make`. On Linux, use
your terminal.

```bash
make
make check
```

`make` builds `rengrep` and `contract_test`. `make check` builds both, then
runs `./run_tests.sh`, which reports each test and exits nonzero when any
of them differ.

The first `make check` takes the longest, often more than a minute on
Windows. It saves the output of your installed `grep` in `.grep-cache`, and
later runs read that saved output. A change to your `grep`, `run_tests.sh`,
or a test file makes the next run save the output again.

The gate has two passes. The first runs your tool and `grep` with the same
arguments and compares the two outputs byte for byte. It does that across
all 32 flag subsets, 7 patterns, and 6 files: 1344 comparisons. The second
is `contract_test`. It calls the four routines directly. It checks the
capacity argument, the boundary rules, the formatter, the parser, and the
register discipline. Both passes run every time, because each one catches
what the other cannot.

## Reading a First Run

The assembly files ship as stubs that assemble and link as-is, so the build
works before you write any code. Right now the parser stub exits 2 for
every command. The gate requires exit 0 for a valid invocation, so all
1345 checks fail. That red run is the correct starting state for a starter.
Expect the first passing cells once `args.asm` and `lines.asm` are in
place, and the badge turns green when the matching and formatting routines
are done.

The provided files are fixtures. The grader compares your fork against the
starter. An edit to `driver.c`, `Makefile`, `run_tests.sh`, or a `tests/`
file appears as a diff in the open.

## Documentation

The three sections at the end of this file are yours. Complete Design Notes
and Subsystem Ownership before the Week 1 progress report. Complete Quirks
and Issues before the Week 3 progress report. Each section says what it
needs. Leave the rest of this file as it is.

---

## Design Notes

Complete this section before the Week 1 progress report. The syllabus asks
for problem analysis, a solution architecture, and an estimated timeline.
Keep each part short. Update it when the plan changes.

### Problem analysis

`rengrep` prints the lines that contain a literal pattern.

| Flag | Effect |
|---|---|
| `-n` | Prefix each line with its 1-based number and `:` |
| `-c` | Print only the count of selected lines |
| `-v` | Select the lines that do not match |
| `-i` | Ignore case, but print the original line |
| `-w` | Match only where the pattern is a whole word (`[A-Za-z0-9_]` boundaries) |

The oracle is `LC_ALL=C grep -F`. Correct means byte-identical output.
`-F` is a substring search, so `cat` matches inside `concatenate`. Only
`-w` rejects that match.

### Solution architecture

`driver.c` reads the file, loops over the lines, and prints. It calls
four routines, all cdecl. Each routine preserves `ebx`, `esi`, `edi`,
and `ebp`, and returns in `eax`.

| Routine | File | Approach |
|---|---|---|
| `parse_args` | `args.asm` | `cld`, then `repne scasb` finds each flag char in `flag_chars` (`n c v i w`, bit order). Bit = `1 << index`. The first positional is the pattern, the second is the file. |
| `index_lines` | `lines.asm` | One pass over the buffer. Each `0x0A` closes a line, recorded as `{offset, length}` without the newline. Trailing bytes after the last newline form a final line. `len == 0` gives 0 lines. Stops at `max`. |
| `line_matches` | `match.asm` | Tries each start in `0..linelen-patlen` (signed bound). `repe cmpsb` when `fold == 0`. A register-folding loop when `fold != 0`, so the buffer is never written. On `whole`, it checks the bytes before and after the match and keeps scanning on failure. |
| `int_to_dec` | `fmt.asm` | Divides by 10 and pushes each remainder. Pops them into `out`. Bottom-tested, so 0 prints `0`. |

### Timeline

| Week | Goal | Owner |
|---|---|---|
| 1 | `args.asm`, `lines.asm`: prototype runs on `sample.txt` | Dejel, Romyr |
| 2 | `match.asm` (no flags, `-i`), `fmt.asm` (`-n`, `-c`) | Andrian, Dejel |
| 3 | `-w`, edge cases, extra tests, `make check` green, Quirks | All |
| 4 | Defense | All |

## Subsystem Ownership

Complete this section before the Week 1 progress report. The manual lists
the three subsystems. Each member owns one. In a group of four, two members
share one. The commit history must agree with this table.

| Subsystem | Owner |
|---|---|
| Buffering and lines (`lines.asm`) | Romyr (@Romyr05) |
| Matching (`match.asm`) | Andrian Lloyd Maagma (@andrianllmm) |
| Formatting and flags (`fmt.asm`, `args.asm`, the tests you add) | Dejel Cyrus De Asis (@dejely) |

## Quirks and Issues

Complete this section before the Week 3 progress report. The syllabus asks
for documentation of quirks and issues with the complete implementation.
One entry per item. State what happens, what causes it, and what the group
did about it.

### Known issues

- **`-i` folds ASCII letters only.** Bytes of 0x80 and above are compared
  as raw bytes, so `É` does not match `é`. The folding loop only adds 32 to
  `A`-`Z`. This agrees with `LC_ALL=C grep`, which the gate uses, so we left
  it.
- **CRLF files keep the `\r` in the line.** `index_lines` cuts at `\n`
  only, so `\r` counts toward the length and is printed back. The gate's
  `diff --strip-trailing-cr` hides it. `-w` treats `\r` as a non-word byte, so `x\r`
  matches `-w x`, as in grep. We did
  not strip it, since grep prints it too.
- **Files of `INT_MAX` bytes or more are refused.** The driver allocates
  `len + 1` index entries, so it rejects them. This is in `driver.c`, which
  we may not modify, so we left it.
- **`int_to_dec` takes non-negative input only.** It uses unsigned `div`,
  so a negative `n` prints as a large unsigned number. The driver only
  passes counts and line numbers, so it never happens.

### Quirks

- **`cat` matches `concatenate`.** The pattern is a literal substring, so
  the match is correct. `-w` is what excludes it. The oracle is the
  grep on the machine, not our expectation.
- **A failed `-w` check does not end the search.** `concatenate` fails at
  offset 3, but a later start can still be a whole word. `.matched` jumps to
  `.next` on a failed check, so the scan continues.
- **The empty pattern reached `repe cmpsb` with a stale ZF.** With
  `ecx = 0` the `rep` runs nothing and `je` read whatever came before. We
  put `test ecx, ecx` before it, which sets ZF. The folding path has its own
  `jz .matched` guard, since it compares before it checks the count.
- **A pattern longer than the line would run off the buffer.**
  `linelen - patlen` is negative, and an unsigned jump reads it as huge. The
  bound uses `jl` and `jg`, so the scan is skipped.
- **`-c -v ""` prints nothing, but `-c -v -w ""` prints a count.** This is
  grep's behaviour and `driver.c` reproduces it. Under `-w` an empty
  pattern matches only where both neighbours are non-word or absent, such
  as an empty line, so `-v` counts the other lines.
- **The folding path does not use `repe cmpsb`.** It compares raw bytes, so
  `-i` uses a `lodsb` loop that lowercases both bytes in registers. The
  buffer is never written, so `-i` prints the original case.
- **Table index after `repne scasb`.** A hit also decrements `ecx`, so the
  index is `flag_count - ecx - 1`, not `flag_count - ecx`. Reading `ecx`
  directly sets the wrong flag bit. `args.asm` does it with a `neg`/`add`
  pair.
- **Flags may come after the pattern, and `-` alone is positional.** Every
  token is checked for a leading `-`, wherever it sits, so `cat -n file`
  works. A third positional returns -1.
- **`line_matches` saves registers with `pusha`.** It is simpler than
  saving only `ebx`, `esi` and `edi`, and the contract test passes. It
  costs a few extra pushes per line.
