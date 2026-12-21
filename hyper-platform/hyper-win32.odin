#+build windows
package hyper_platform

import "core:fmt"
import "core:c/libc"
import win32 "core:sys/windows"

EXECUTABLE_EXTENSION :: ".exe"

stdout_handle: win32.HANDLE
stderr_handle: win32.HANDLE

// https://stackoverflow.com/questions/1388871/how-do-i-get-a-list-of-available-serial-ports-in-win32
init :: proc() -> bool
{
  stdout_handle = win32.GetStdHandle(win32.STD_OUTPUT_HANDLE)
  stderr_handle = win32.GetStdHandle(win32.STD_ERROR_HANDLE)

  return stdout_handle != nil && stderr_handle != nil
}

write_console_unicode :: proc(s: string) -> bool
{
  buf := win32.utf8_to_utf16_alloc(s, context.temp_allocator)
  ok := win32.WriteConsoleW(stdout_handle, &buf[0], u32(len(buf)), nil, nil)
  return bool(ok)
}

@(private="file")
orig_mode: win32.DWORD

@(private="file")
orig_out_mode: win32.DWORD

@(private="file")
in_changed, out_changed: bool

enable_raw_mode :: proc() {
	// Get a handle to the standard input.
	stdin := win32.GetStdHandle(win32.STD_INPUT_HANDLE)
	assert(stdin != win32.INVALID_HANDLE_VALUE)

	// Get the original terminal mode.
	ok := win32.GetConsoleMode(stdin, &orig_mode)
	assert(ok == true)

	// Reset to the original attributes at the end of the program.
	libc.atexit(disable_raw_mode)

	// Copy, and remove the
	// ENABLE_ECHO_INPUT (so what is typed is not shown) and
	// ENABLE_LINE_INPUT (so we get each input instead of an entire line at once) flags.
	raw := orig_mode
	raw &= ~win32.ENABLE_ECHO_INPUT
	raw &= ~win32.ENABLE_LINE_INPUT
  raw |= win32.ENABLE_VIRTUAL_TERMINAL_INPUT
	ok = win32.SetConsoleMode(stdin, raw)
	assert(ok == true)

  in_changed = true
  stdout := win32.GetStdHandle(win32.STD_OUTPUT_HANDLE)
  if stdout != win32.INVALID_HANDLE_VALUE && stdout != nil {
    if win32.GetConsoleMode(stdout, &orig_out_mode) {
      om := orig_out_mode
      om |= win32.ENABLE_PROCESSED_OUTPUT
      om |= win32.ENABLE_VIRTUAL_TERMINAL_PROCESSING
      if win32.SetConsoleMode(stdout, om) {
        out_changed = true
      }
    }
  }
}

disable_raw_mode :: proc "c" () {
	stdin := win32.GetStdHandle(win32.STD_INPUT_HANDLE)
  if in_changed {
    win32.SetConsoleMode(stdin, orig_mode)
    in_changed = false
  }
  if out_changed {
    stdout := win32.GetStdHandle(win32.STD_OUTPUT_HANDLE)
    win32.SetConsoleMode(stdout, orig_out_mode)
    out_changed = false
  }
}

set_utf8_terminal :: proc() {
	win32.SetConsoleOutputCP(.UTF8)
	win32.SetConsoleCP(.UTF8)
}

open_uart :: proc(baud_rate: u32, name: string = "") -> bool
{
  name := name
  handle: win32.HANDLE = win32.INVALID_HANDLE_VALUE
  if name == "" || name == "auto" {
    for i in 0..<256 {
      name = fmt.tprintf(`\\.\COM%d`, i)
      buf := win32.utf8_to_wstring_alloc(name, context.temp_allocator)
      handle = win32.CreateFileW(buf, win32.GENERIC_READ, win32.FILE_SHARE_READ, nil, win32.OPEN_EXISTING, win32.FILE_ATTRIBUTE_READONLY, nil)
  
      if handle != win32.INVALID_HANDLE_VALUE {
        break
      }
    }

    if handle == win32.INVALID_HANDLE_VALUE {
      fmt.eprintfln("[windows] Could not find any open uart ports to choose automatically from")
      return false
    } else {
      fmt.printfln("[info] Port chosen: %s", name)
    }
  } else {
    buf := win32.utf8_to_wstring_alloc(name, context.temp_allocator)
    handle := win32.CreateFileW(buf, win32.GENERIC_READ, win32.FILE_SHARE_READ, nil, win32.OPEN_EXISTING, win32.FILE_ATTRIBUTE_READONLY, nil)
    if handle == win32.INVALID_HANDLE_VALUE {
      fmt.eprintfln("[windows] Could not open uart comm handle: %d", win32.GetLastError())
      return false
    }
  }
  defer win32.CloseHandle(handle)

  dcb: win32.DCB
  if !win32.GetCommState(handle, &dcb) {
    fmt.eprintfln("[windows] Could not get DCB info for uart: %d", win32.GetLastError())
    return false
  }

  dcb.BaudRate = baud_rate;
  dcb.ByteSize = 8;
  if !win32.SetCommState(handle, &dcb) {
    fmt.eprintfln("[windows] Could not set DCB info for uart: %d", win32.GetLastError())
    return false
  }

  timeouts: win32.COMMTIMEOUTS
  if !win32.GetCommTimeouts(handle, &timeouts) {
    fmt.eprintfln("[windows] Could not get uart comm timeouts: %d", win32.GetLastError())
    return false
  }

  fmt.println("prev timeouts:", timeouts)
  // TODO: are these timeouts what we want?
  timeouts.ReadIntervalTimeout = 0;
  timeouts.ReadTotalTimeoutMultiplier = 0;
  timeouts.ReadTotalTimeoutConstant = 1;
  timeouts.WriteTotalTimeoutMultiplier = 0;
  timeouts.WriteTotalTimeoutConstant = 0;

  if !win32.SetCommTimeouts(handle, &timeouts) {
    fmt.eprintfln("[windows] Could not set uart comm timeouts: %d", win32.GetLastError())
    return false
  }

  // Enable all events (temporary ?)
  event_mask: u32 = win32.EV_BREAK | win32.EV_CTS | win32.EV_DSR | win32.EV_ERR |
                    win32.EV_RING | win32.EV_RING | win32.EV_RLSD |
                    win32.EV_RXCHAR | win32.EV_RXFLAG | win32.EV_TXEMPTY
  if !win32.SetCommMask(handle, win32.EV_RXCHAR) {
    fmt.eprintfln("[windows] Could not set uart comm mask: %d", win32.GetLastError())
    return false
  }

  fmt.println("[info] Starting communication event loop, use Ctrl+C to stop")

  readbuf: [4096]u8
  // NOTE: win32 readfile takes a 32 bit nº
  #assert(size_of(readbuf) < 0xFFFFFFFF)
  for {
    if !win32.WaitCommEvent(handle, &event_mask, nil) {
      fmt.printfln("[warn] WaitCommEvent failed: %d", win32.GetLastError())
      continue
    }
    if event_mask == 0 {
      fmt.printfln("[warn] WaitCommEvent error: %d", win32.GetLastError())
    }

    fmt.printfln("[info] Comm event: %x", event_mask)
    if event_mask & win32.EV_RXCHAR != 0 {
      bytes_read: u32 = size_of(readbuf)
      for bytes_read == size_of(readbuf) {
        ok := bool(win32.ReadFile(handle, &readbuf[0], size_of(readbuf), &bytes_read, nil))
        fmt.printfln("%s", string(readbuf[:bytes_read]))
      }
    }
  }

  return true
}
