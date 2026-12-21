#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:os"
import "core:fmt"
import "core:mem"
import "core:terminal/ansi"

import common "../hyper-common"

run_doctor :: proc() -> bool
{
  section_title :: proc(title: string)
  {
    if !common.COLOR_ENABLED {
      fmt.printfln("\n== %s ==", title)
    } else {
      fmt.printfln(ansi.CSI + ansi.BOLD + ";" + ansi.FG_CYAN + ansi.SGR + 
                   "\n== %s ==" + ansi.CSI + ansi.RESET + ansi.SGR, title)
    }
  }

  print_status_item :: proc(label, status, value: string, detail: string = "")
  {
    if !common.COLOR_ENABLED {
      fmt.printfln("  {:12s} {:20s} {:s}", status, label, value)
    } else {
      fmt.printfln("  {:12s} " + 
        ansi.CSI + ansi.BOLD + ansi.SGR + "{:20s}" + ansi.CSI + ansi.RESET + ansi.SGR +
        " {:s}", status, label, value)
    }
    if detail != "" {
      common.print_detail("detail", detail)
    }
  }

  section_title("Toolchain")
  if ensure_required_toolchain() {
    common.print_note("installed correctly", .Ok)
  } else {
    common.print_note("missing some tools", .Wrong)
  }

  issues: [dynamic]string
  arm_gcc, programmer, clt_version := inspect_clt()
  uv_path := uv_executable_path()
  uv_version: string
  if uv_path != "" {
    uv_version = common.read_command_first_line({uv_path, "--version"})
  }

  if arm_gcc.path == "" {
    append(&issues, "arm-none-eabi-gcc missing from PATH")
  }
  if clt_version == "" {
    append(&issues, "STM32CubeCLT version could not be inferred from tool paths")
  } else if clt_version != common.DEFAULT_REQUIRED_CLT_VERSION {
    append(&issues, fmt.tprintf("STM32CubeCLT %s detected, expected %s", clt_version, common.DEFAULT_REQUIRED_CLT_VERSION))
  }
  if uv_path == "" {
    append(&issues, "uv is not installed")
  }

  overall_status := "ok" if len(issues) == 0 else "wrong"

  buf: [32]u8
  mem.set(&buf[0], '=', 32)
  if !common.COLOR_ENABLED {
    fmt.printfln("Hyper Doctor %v", overall_status)
    fmt.printfln("%s", string(buf[:]))
  } else {
    fmt.printfln(ansi.CSI + ansi.BOLD + ansi.SGR + "Hyper Doctor %v" + ansi.CSI + ansi.RESET + ansi.SGR, overall_status)
    fmt.printfln(ansi.CSI + ansi.FAINT + ansi.SGR + "%s" + ansi.CSI + ansi.RESET + ansi.SGR, string(buf[:]))
  }

  section_title("Environment")
  common.print_detail("repo", common.REPO_ROOT)
  common.print_detail("default preset", common.DEFAULT_PRESET)
  common.print_detail("default flash", fmt.tprint(common.DEFAULT_FLASH_METHOD))
  common.print_detail("default baud", fmt.tprint(common.DEFAULT_UART_BAUD))
  common.print_detail("latest elf", "present" if os.exists(common.LATEST_ELF) else "missing")

  section_title("Toolchain")
  print_status_item(
    "arm-none-eabi-gcc",
    "ok" if arm_gcc.path != "" else "missing",
    arm_gcc.path if arm_gcc.path != "" else "not found",
  )
  if arm_gcc.version_line != "" {
    common.print_detail("version", arm_gcc.version_line)
  }
  print_status_item(
    "STM32_Programmer",
    "ok" if programmer.path != "" else "missing",
    programmer.path if programmer.path != "" else "not found",
  )
  if programmer.version_line != "" {
    common.print_detail("version", programmer.version_line)
  }
  print_status_item(
    "STM32CubeCLT",
    overall_status,
    fmt.tprintf("detected=%s expected=%s",
      clt_version if clt_version != "" else "unknown",
      common.DEFAULT_REQUIRED_CLT_VERSION,
    ),
  )

  for issue in issues {
    common.print_note(issue, .Wrong)
  }

  section_title("Host Tools")
  tools := []string{"python3", "cmake", "ninja", "openocd", "tio", "cu", "odin"}
  for tool in tools {
    path := common.command_path(tool, context.temp_allocator)
    if path != "" {
      print_status_item(tool, "ok", path)
    } else {
      print_status_item(tool, "missing", "not found")
    }
  }
  print_status_item("uv", 
    "ok" if uv_path != "" else "missing", 
    uv_path if uv_path != "" else "not found",
  )
  if uv_version != "" {
    common.print_detail("version", uv_version)
  }

  resolved_uart_tool := resolve_uart_tool(.auto)
  print_status_item("uart tool", "ok", fmt.tprint(resolved_uart_tool))

  section_title("Serial")
  ports := find_serial_ports()
  if len(ports) == 0 {
    print_status_item("serial ports", "warn", "none detected")
  } else if len(ports) == 1 {
    print_status_item("serial port", "ok", ports[0])
  } else {
    print_status_item("serial ports", "ok", fmt.tprint(len(ports), "detected"))
    for port in ports {
      common.print_detail("port", port)
    }
  }

  section_title("Repo Helpers")
  print_status_item(
    "stlib build.py",
    "ok" if os.exists(common.STLIB_BUILD_SCRIPT) else "missing",
    common.STLIB_BUILD_SCRIPT,
  )
  print_status_item(
    "stlib sim tests",
    "ok" if os.exists(common.STLIB_SIM_TESTS_SCRIPT) else "missing",
    common.STLIB_SIM_TESTS_SCRIPT,
  )
  print_status_item(
    "hard fault tool",
    "ok" if os.exists(common.HARD_FAULT_ANALYSIS_SCRIPT) else "missing",
    common.HARD_FAULT_ANALYSIS_SCRIPT,
  )

  section_title("Summary")
  if len(issues) != 0 {
    common.print_note("doctor failed", .Wrong)
  } else {
    common.print_note("doctor passed", .Ok)
  }
  return len(issues) == 0
}
