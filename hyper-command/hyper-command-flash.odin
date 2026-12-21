#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:os"
import "core:fmt"

import cmdline "../hyper-cmdline"
import common "../hyper-common"

resolve_flash_method :: proc(req: cmdline.Hyper_FlashMethod) -> cmdline.Hyper_FlashMethod
{
  found_stm32prog := common.command_path("STM32_Programmer_CLI", context.temp_allocator) != ""
  found_openocd := common.command_path("openocd", context.temp_allocator) != ""
  if req != .auto {
    if req == .stm32prog && !found_stm32prog {
      fmt.eprintln("STM32_Programmer_CLI is not available in PATH.")
      return .auto
    }
    if req == .openocd && !found_openocd {
      fmt.eprintln("openocd is not available in PATH.")
      return .auto
    }
  }

  if found_stm32prog { return .stm32prog }
  if found_openocd { return .openocd }
  fmt.eprintln("No supported flash tool found. Install STM32_Programmer_CLI or openocd.")
  return .auto
}

run_preflash_check :: proc(skip_preflight: bool) -> bool
{
  if skip_preflight {
    common.print_note("preflight skipped", .Warn)
    return true
  }
  common.ensure_file(common.PREFLASH_CHECK_SCRIPT, "preflash helper")
  target, _ := os.join_path({common.REPO_ROOT, "out", "build"}, context.temp_allocator)
  common.print_action("Preflight", {{"target", target}})
  status := common.run_command({"python3", common.PREFLASH_CHECK_SCRIPT, target})
  if status.exit_code == 0 {
    common.print_note("preflight passed", .Ok)
  } else {
    common.print_note(fmt.tprintf("preflight failed. Exit code: %d", status.exit_code), .Wrong)
  }
  return status.exit_code == 0
}

run_flash :: proc(elf: string, method: cmdline.Hyper_FlashMethod, verify, skip_preflight: bool) -> bool
{
  elf := elf
  if elf == "" { elf = common.LATEST_ELF }
  if !common.ensure_file(elf, "Elf image") { return false }
  resolved_method := method
  if method == .none { resolved_method = common.DEFAULT_FLASH_METHOD }
  resolved_method = resolve_flash_method(resolved_method)
  if resolved_method == .auto || resolved_method == .none {
    fmt.eprintfln("Could not resolve flash method")
    return false
  }
  common.print_action("Flash", {
    {"elf", elf},
    {"method", fmt.tprint(resolved_method)},
    {"verify", "yes" if verify else "no"},
  })
  if !run_preflash_check(skip_preflight) { return false }

  cmd := make([dynamic]string, context.temp_allocator)
  if resolved_method == .stm32prog {
    append(&cmd, "STM32_Programmer_CLI", "-c", "port=SWD", "mode=UR", "-w", elf)
    if verify {
      append(&cmd, "-v")
    }
    append(&cmd, "-rst")
    status := common.run_command(cmd[:])
    if status.exit_code == 0 {
      common.print_note("flash completed", .Ok)
    } else {
      common.print_note(fmt.tprintf("flash failed. Exit code: %d", status.exit_code), .Wrong)
    }
    return true
  }

  stlink_cfg, _ := os.join_path({common.REPO_ROOT, ".vscode", "stlink.cfg"}, context.temp_allocator)
  stm_cfg, _ := os.join_path({common.REPO_ROOT, ".vscode", "stm32h7x.cfg"}, context.temp_allocator)
  append(&cmd, "openocd", "-f", stlink_cfg, stm_cfg)
  if verify {
    verify_cmd := cmd
    append(&verify_cmd, "-c", fmt.tprintf("program %s verify reset exit", elf))
    status := common.run_command(verify_cmd[:])
    if status.exit_code == 0 {
      common.print_note("flash completed", .Ok)
      return true
    }
    common.print_note("OpenOCD verify failed, retrying without verify", .Warn)
  }

  append(&cmd, "-c", fmt.tprintf("program %s reset exit", elf))
  status := common.run_command(cmd[:])
  if status.exit_code == 0 {
    common.print_note("flash completed", .Ok)
  } else {
    common.print_note(fmt.tprintf("flash failed. Exit code: %d", status.exit_code), .Wrong)
  }
  return status.exit_code == 0
}
