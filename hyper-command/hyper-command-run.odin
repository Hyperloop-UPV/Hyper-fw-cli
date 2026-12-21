#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:fmt"
import "core:mem"
import "core:terminal/ansi"

import cmdline "../hyper-cmdline"
import common "../hyper-common"

// run command 'run'
run_run :: proc(run: cmdline.Hyper_RunCommand) -> bool
{
  run := run
  buf: [16]u8
  mem.set(&buf[0], '=', 16)
  fmt.println(ansi.CSI + ansi.BOLD + ansi.SGR + "Hyper Run" + ansi.CSI + ansi.RESET + ansi.SGR)
  fmt.printfln(ansi.CSI + ansi.FAINT + ansi.SGR + "%.*s", ansi.CSI + ansi.RESET + ansi.SGR, 16, &buf[0])
  inject_at(&run.overflow, 0, run.extra_cxx_flags)
  build_ok := run_build(run)
  if !build_ok {
    fmt.eprintfln("Failed to build")
    return false
  }

  if !run_flash(run.elf, run.method, !run.no_verify, run.skip_preflight) {
    fmt.eprintfln("Failed to flash elf")
    return false
  }
  if run.uart {
    if !run_uart(run.port, run.baud, run.uart_tool) {
      fmt.eprintfln("Failed to open uart port")
      return false
    }
  } else {
    common.print_note("run completed", .Ok)
  }
  return true
}