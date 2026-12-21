#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:io"
import "core:os"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:unicode/utf8"

import cmdline "../hyper-cmdline"
import platform "../hyper-platform"

// TODO: Do arrow up, arrow down
get_line :: proc(allocator: mem.Allocator) -> string {
	buf := make([dynamic]byte, allocator)
	in_stream := os.to_stream(os.stdin)

	for {
		// Read a single character at a time.
		ch, sz, err := io.read_rune(in_stream)
		switch {
		case err != nil:
			fmt.eprintfln("\nError: %v", err)
			os.exit(1)

		// End line
		case ch == '\n': // Posix
			fallthrough
		case ch == '\r': // Windows
			fmt.println()
			return string(buf[:])

		// Backspace
		case ch == '\u007f': // Posix
			fallthrough
		case ch == '\b':     // Windows
			_, bs_sz := utf8.decode_last_rune(buf[:])	
			if bs_sz > 0 {
				resize(&buf, len(buf)-bs_sz)
				// Replace last character with a space.
				fmt.print("\b \b")
			}
		case:
			bytes, _ := utf8.encode_rune(ch)
			append(&buf, ..bytes[:sz])

      fmt.print(ch)
		}
	}
}

split_words :: proc(line: string, allocator: mem.Allocator) -> (words: []string) {
  is_space :: proc(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r'
  }

  out := make([dynamic]string, allocator)

  for i := 0; i < len(line); {
    // Skip leading whitespace
    for i < len(line) && is_space(line[i]) {
      i += 1
    }
    if i >= len(line) { break }

    word := make([dynamic]u8, allocator)
    started := false

    for i < len(line) && !is_space(line[i]) {
      started = true
      c := line[i]

      switch c {
        case '\'': {
          i += 1
          for i < len(line) && line[i] != '\'' {
            append(&word, line[i])
            i += 1
          }
          if i < len(line) {
            // consume closing quote
            i += 1
          }
        }

        case '"': {
          i += 1
          for i < len(line) && line[i] != '"' {
            if line[i] == '\\' && i + 1 < len(line) {
              append(&word, line[i + 1])
              i += 2
            } else {
              append(&word, line[i])
              i += 1
            }
          }
          if i < len(line) {
            // consume closing quote
            i += 1
          }
        }

        case '\\': {
          if i + 1 < len(line) {
            append(&word, line[i + 1])
            i += 2
          } else {
            i += 1 // trailing backslash is dropped
          }
        }

        case: {
          append(&word, c)
          i += 1
        }
      }
    }

    if started {
      s := strings.clone_from(word[:], allocator)
      append(&out, s)
    }
    delete(word)
  }

  return out[:]
}

run_cli :: proc(depth: int = 1) -> bool
{
  platform.set_utf8_terminal()

  platform.enable_raw_mode()
  defer platform.disable_raw_mode()

  fmt.println("Entering hyper cli, use 'exit' to quit")

  cli_message_buf: [16]u8
  cli_message: string
  if depth != 1 {
    cli_message = fmt.bprintf(cli_message_buf[:], "(hyper %d) ", depth)
  } else {
    cli_message = "(hyper) "
  }

  for {
    free_all(context.temp_allocator)

    fmt.print(cli_message)
    line := get_line(context.temp_allocator)
    cmd := split_words(line, context.temp_allocator)

    if len(cmd) == 0 {
      continue
    }

    if cmd[0] == "exit" {
      break
    }

    opts: cmdline.Hyper_Options
    if !cmdline.parse(&opts, cmd, in_cli = true) {
      continue
    }

    if cmd[0] == "cli" {
      run_cli(depth + 1)
    } else {
      run_hyper_command(&opts, is_cli = true)
    }
  }

  return true
}
