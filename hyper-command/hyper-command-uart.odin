#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:os"
import "core:fmt"
import "core:slice"
import "core:strings"

import cmdline "../hyper-cmdline"
import common "../hyper-common"
import platform "../hyper-platform"

find_serial_ports :: proc() -> []string
{
  port_rank :: proc(port: string) -> int
  {
    if strings.starts_with(port, "/dev/serial/by-id/") { return 0 }
    if strings.starts_with(port, "/dev/cu.usbmodem") { return 1 }
    if strings.starts_with(port, "/dev/ttyACM") { return 2 }
    if strings.starts_with(port, "/dev/cu.usbserial") { return 3 }
    if strings.starts_with(port, "/dev/ttyUSB") { return 4 }
    if strings.starts_with(port, "/dev/cu.wchusbserial") { return 5 }
    if strings.starts_with(port, "/dev/tty.usbmodem") { return 6 }
    if strings.starts_with(port, "/dev/tty.usbserial") { return 7 }
    if strings.starts_with(port, "/dev/tty.wchusbserial") { return 8 }
    return 99
  }

  ports := make([dynamic]string, context.temp_allocator)
  for pat in common.SERIAL_PATTERNS {
    matches, _ := os.glob(pat, context.temp_allocator)
    for mat in matches {
      if !slice.contains(ports[:], mat) {
        append(&ports, mat)
      }
    }
  }

  Context :: struct {
    key: proc(string) -> int,
  }
  ctx := &Context{port_rank}
  slice.sort_by_generic_cmp(ports[:], proc(lhs, rhs: rawptr, user_data: rawptr) -> slice.Ordering {
    i, j := (^string)(lhs)^, (^string)(rhs)^

    ctx := (^Context)(user_data)
    rank_a := ctx.key(i)
    rank_b := ctx.key(j)

    switch {
      case rank_a < rank_b: return .Less
      case rank_a > rank_b: return .Greater
    }
    switch {
      case i < j: return .Less
      case i > j: return .Greater
    }
    return .Equal
  }, ctx)

  return ports[:]
}

choose_serial_port :: proc(req: string) -> string
{
  explicit := req if req != "" else common.DEFAULT_UART_PORT
  if explicit != "" && explicit != "auto" {
    return explicit
  }

  when ODIN_OS == .Windows {
    // Gets chosen auto in open_uart if not specified
    return "auto"
  }

  ports := find_serial_ports()
  if len(ports) == 0 {
    fmt.eprintfln("No USB serial port detected. Connect the board or pass --port explicitly")
    return ""
  }
  if len(ports) == 1 {
    return ports[0]
  }

  preferred_prefixes := []string {
    "/dev/serial/by-id/",
    "/dev/cu.usbmodem",
    "/dev/ttyACM",
    "/dev/cu.usbserial",
    "/dev/ttyUSB",
  }
  for prefix in preferred_prefixes {
    for port in ports {
      if strings.starts_with(port, prefix) {
        return port
      }
    }
  }

  fmt.eprintln("Multiple UART ports detected. Pass --port explicitly:")
  for port in ports {
    fmt.eprintfln("  - %s", port)
  }
  return ""
}

resolve_uart_tool :: proc(req: cmdline.Hyper_UartTool) -> cmdline.Hyper_UartTool
{
  tio_found := common.command_path("tio", context.temp_allocator) != ""
  cu_found := common.command_path("cu", context.temp_allocator) != ""
  if req != .auto {
    if (req == .tio && !tio_found) || (req == .cu && !cu_found) {
      fmt.eprintfln("UART tool '%v' is not available in PATH.", req)
      return .auto
    }
  }

  if tio_found { return .tio }
  if cu_found { return .cu }
  fmt.eprintfln("No supported UART tool found. Install 'tio' or ensure 'cu' is available.")
  return .auto
}

run_uart :: proc(port: string, baud: int, tool: cmdline.Hyper_UartTool) -> bool
{
  baud := baud
  resolved_port := port
  if port == "" { resolved_port = common.DEFAULT_UART_PORT }
  resolved_port = choose_serial_port(resolved_port)

  resolved_tool := tool
  if tool == .none { resolved_tool = common.DEFAULT_UART_TOOL }
  resolved_tool = resolve_uart_tool(resolved_tool)

  if resolved_port == "" {
    fmt.eprintfln("Could not resolve uart port %s", port)
    return false
  }
  if resolved_tool == .auto || resolved_tool == .none {
    fmt.eprintfln("Could not resolve uart tool %v", tool)
    return false
  }

  if baud == 0 { baud = common.DEFAULT_UART_BAUD }
  common.print_action("UART", {
    {"tool", fmt.tprint(resolved_tool)},
    {"port", resolved_port},
    {"baud", fmt.tprint(baud)},
  })
  common.print_note("opening interactive UART session", .Info)

  when ODIN_OS == .Windows {
    platform.open_uart(baud_rate = u32(baud), name = port)
    return true
  } else {
    platform.open_uart(baud_rate = u32(baud), name = port)
  }

  // TODO: Inspect process info?
  if resolved_tool == .tio {
    common.exec_command({"tio", "--baudrate", fmt.tprint(baud), resolved_port}, wait = true)
  } else if resolved_tool == .cu {
    common.exec_command({"cu", "-l", resolved_port, "-s", fmt.tprint(baud)}, wait = true)
  } else {
    fmt.eprintfln("Unsupported UART tool %v", resolved_tool)
    return false
  }
  return true
}
