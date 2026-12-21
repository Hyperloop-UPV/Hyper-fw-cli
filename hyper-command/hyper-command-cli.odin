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

get_line :: proc(history: ^[dynamic]string, allocator: mem.Allocator, prompt: string = "") -> string {
  clear_line :: #force_inline proc() {
    fmt.print("\r\x1b[K", flush = false)
  }

  // Redraw the line from byte index `from` to end of buffer, then move the
  // terminal cursor back to byte position `cursor`
  redraw_from :: proc(buf: ^[dynamic]byte, from: int, cursor: int) {
    tail := string(buf[:][from:])
    fmt.print("\x1b[K", flush = false)
    fmt.print(tail, flush = false)
    // Move cursor back to `cursor` by counting runes after it.
    after := buf[:][cursor:]
    back := 0
    for len(after) > 0 {
      _, rs := utf8.decode_rune(after)
      if rs == 0 { break }
      after = after[rs:]
      back += 1
    }
    for _ in 0 ..< back {
      fmt.print("\b", flush = false)
    }
    fmt.print("", flush = true)
  }

  // Insert `data` at byte index `idx` in buf
  insert_at :: proc(buf: ^[dynamic]byte, idx: int, data: []byte) {
    old_len := len(buf)
    resize(buf, old_len + len(data))
    b := buf[:]
    copy(b[idx + len(data):], b[idx:old_len])
    copy(b[idx:], data)
  }

  handle_csi :: proc(history: ^[dynamic]string, buf: ^[dynamic]byte,
    hist_saved: ^string, hist_idx: ^int,
    cursor: ^int, final_ch: rune, prompt: string)
  {
    switch final_ch {
    // Up arrow
    case 'A':
      if hist_idx^ > 0 {
        if hist_idx^ == len(history) {
          // save what was typed
          delete(hist_saved^)
          hist_saved^ = strings.clone_from(buf[:], context.allocator)
        }
        hist_idx^ -= 1
        clear(buf)
        append(buf, ..transmute([]u8)history^[hist_idx^])
        cursor^ = len(buf)
        clear_line()
        fmt.print(prompt, flush = false)
        fmt.print(string(buf[:]))
      }

    // Down arrow
    case 'B':
      if hist_idx^ < len(history) {
        hist_idx^ += 1
        clear(buf)
        if hist_idx^ == len(history) {
          append(buf, ..transmute([]u8)hist_saved^)
        } else {
          append(buf, ..transmute([]u8)history^[hist_idx^])
        }
        cursor^ = len(buf)
        clear_line()
        fmt.print(prompt, flush = false)
        fmt.print(string(buf[:]))
      }

    // Left arrow
    case 'D':
      if cursor^ > 0 {
        _, rs := utf8.decode_last_rune(buf[:][:cursor^])
        if rs > 0 {
          cursor^ -= rs
          fmt.print("\b")
        }
      }

    // Right arrow
    case 'C':
      if cursor^ < len(buf) {
        r, rs := utf8.decode_rune(buf[:][cursor^:])
        if rs > 0 {
          cursor^ += rs
          fmt.print(r)
        }
      }
    }
  }

  buf := make([dynamic]byte, allocator)
  defer delete(buf)

  in_stream := os.to_stream(os.stdin)

  // not browsing history at the start
  hist_idx := len(history)
  hist_saved := ""
  defer delete(hist_saved)
  cursor := 0

  for {
    ch, _, err := io.read_rune(in_stream)
    switch {
    case err != nil: {
      fmt.eprintfln("\nError: %v", err)
      os.exit(1)
    }

    // ESC
    case ch == 0x1b:
      ch2, _, err2 := io.read_rune(in_stream)
      if err2 != nil {
        continue
      }

      final_ch: rune = 0

      if ch2 == '[' {
        // CSI: skip parameters/intermediates until the final byte
        for {
          c, _, e := io.read_rune(in_stream)
          if e != nil { break }
          if c >= 0x40 && c <= 0x7e {
            final_ch = c
            break
          }
        }
      } else if ch2 == 'O' {
        // SS3: the next rune is the final byte, e.g. ESC O A
        c, _, e := io.read_rune(in_stream)
        if e == nil {
          final_ch = c
        }
      } else {
        continue
      }

      handle_csi(history, &buf, &hist_saved, &hist_idx, &cursor, final_ch, prompt)

    // newline
    case ch == '\n': // POSIX
      fallthrough
    case ch == '\r': // Windows
      fmt.println()
      result := strings.clone_from(buf[:], allocator)
      if len(result) > 0 {
        hist_copy := strings.clone_from(result, context.allocator)
        append(history, hist_copy)
      }
      return result

    // Ctrl + backspace:
    case ch == 0x17:
      i := cursor
      // Skip trailing whitespace
      for i > 0 {
        r, rs := utf8.decode_last_rune(buf[:i])
        if rs == 0 { break }
        if r == ' ' || r == '\t' {
          i -= rs
        } else {
          break
        }
      }
      // Skip the word itself
      for i > 0 {
        r, rs := utf8.decode_last_rune(buf[:i])
        if rs == 0 { break }
        if r == ' ' || r == '\t' { break }
        i -= rs
      }
      deleted_bytes := cursor - i
      if deleted_bytes > 0 {
        // Count runes deleted (for column movement)
        deleted_runes := 0
        tmp := buf[i:cursor]
        for len(tmp) > 0 {
          _, rs := utf8.decode_rune(tmp)
          if rs == 0 { break }
          tmp = tmp[rs:]
          deleted_runes += 1
        }
        // Remove bytes [i:cursor]
        copy(buf[i:], buf[cursor:])
        resize(&buf, len(buf) - deleted_bytes)
        cursor = i
        for _ in 0 ..< deleted_runes {
          fmt.print("\b", flush = false)
        }
        redraw_from(&buf, cursor, cursor)
      }

    // backspace
    case ch == '\u007f': // POSIX
      fallthrough
    case ch == '\b':     // Windows
      if cursor > 0 {
        _, bs_sz := utf8.decode_last_rune(buf[:][:cursor])
        if bs_sz > 0 {
          new_cursor := cursor - bs_sz
          copy(buf[new_cursor:], buf[cursor:])
          resize(&buf, len(buf) - bs_sz)
          cursor = new_cursor
          fmt.print("\b", flush = false)
          redraw_from(&buf, cursor, cursor)
        }
      }

    case:
      encoded, n := utf8.encode_rune(ch)
      if cursor == len(buf) {
        // Fast path: append at end
        append(&buf, ..encoded[:n])
        cursor += n
        fmt.print(ch, flush = false)
      } else {
        insert_at(&buf, cursor, encoded[:n])
        cursor += n
        redraw_from(&buf, cursor - n, cursor)
      }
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
            // trailing backslash is dropped
            i += 1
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

  fmt.println("Entering hyper cli, use 'exit' to quit; use 'history' to show current command history")

  cli_message_buf: [16]u8
  cli_message: string
  if depth != 1 {
    cli_message = fmt.bprintf(cli_message_buf[:], "(hyper %d) ", depth)
  } else {
    cli_message = "(hyper) "
  }

  history := make([dynamic]string, context.allocator)
  defer {
    for s in history { delete(s) }
    delete(history)
  }

  for {
    free_all(context.temp_allocator)

    fmt.print(cli_message)
    line := get_line(&history, context.temp_allocator, cli_message)
    cmd := split_words(line, context.temp_allocator)

    if len(cmd) == 0 {
      continue
    }

    if cmd[0] == "exit" {
      break
    }

    if cmd[0] == "history" {
      for s, i in history {
        fmt.printfln("%d: %s", i, s)
      }
      continue
    }

    opts: cmdline.Hyper_Options
    if !cmdline.parse(&opts, cmd, in_cli = true) {
      continue
    }

    if cmd[0] == "cli" {
      run_cli(depth + 1)
      // gets disabled on each return from run_cli
      platform.enable_raw_mode()
    } else {
      run_hyper_command(&opts, is_cli = true)
    }
  }

  return true
}
