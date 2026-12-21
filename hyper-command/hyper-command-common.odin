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
import platform "../hyper-platform"

ensure_required_toolchain :: proc(require_cmake := true) -> bool
{
  check_path :: proc(path, tool: string, ignore := false) -> bool
  {
    if path == "" {
      if ignore {
        fmt.eprintfln("Missing %s from path. You might need it for other configurations.", tool)
      } else {
        fmt.eprintfln("Missing %s from path", tool)
        return false
      }
    }
    return true
  }

  ok := true
  armtools_search := []string{
    "arm-none-eabi-gdb",
    "arm-none-eabi-gcc",
    "arm-none-eabi-as",
    "arm-none-eabi-ld",
  }
  for tool in armtools_search {
    path := common.command_path(tool, context.temp_allocator)
    if !check_path(path, tool) {
      ok = false
    }
  }

  gccpath := common.command_path("gcc", context.temp_allocator)
  clangpath := common.command_path("clang", context.temp_allocator)
  if gccpath == "" && clangpath == "" {
    check_path("", "gcc or clang")
    ok = false
  }

  gitpath := common.command_path("git", context.temp_allocator)
  if !check_path(gitpath, "git") {
    ok = false
  }

  cmaketools_search := []string{
    "cmake",
    "ninja",
  }
  for tool in cmaketools_search {
    path := common.command_path(tool, context.temp_allocator)
    if !check_path(path, tool, !require_cmake) {
      ok = false
    }
  }

  return ok
}

known_uv_paths :: proc(allocator := context.allocator) -> []string
{
  home_dir, _ := os.user_home_dir(context.temp_allocator)
  local_path, _ := os.join_path({home_dir, ".local", "bin", "uv" + platform.EXECUTABLE_EXTENSION}, allocator)
  cargo_path, _ := os.join_path({home_dir, ".cargo", "bin", "uv" + platform.EXECUTABLE_EXTENSION}, allocator)

  paths := make([dynamic]string, 0, 2, allocator = allocator)
  if os.is_file(local_path) {
    append(&paths, local_path)
  }
  if os.is_file(cargo_path) {
    append(&paths, cargo_path)
  }

  return paths[:]
}

uv_executable_path :: proc() -> string
{
  path := common.command_path("uv")
  if path != "" { return path }
  candidates := known_uv_paths(context.temp_allocator)
  if len(candidates) != 0 { return candidates[0] }
  return ""
}

//////////////////////////////////

// run any command from hyper-fw-cli
run_hyper_command :: proc(cmd: ^cmdline.Hyper_Options, is_cli: bool) -> bool
{
  ok := true

  switch cmd.command {
    case .build: {
      inject_at(&cmd.build.overflow, 0, cmd.build.extra_cxx_flags)
      ok = run_build(cmd.build)
    }

    case .clean: {
      ok = run_clean(cmd.clean)
    }

    case .cli: {
      ok = run_cli()
    }

    case .doctor: {
      ok = run_doctor()
    }

    case .examples: {
      ok = run_examples(&cmd.examples)
    }

    case .flash: {
      ok = run_flash(cmd.flash.elf, cmd.flash.method, !cmd.flash.no_verify, cmd.flash.skip_preflight)
    }

    case .hardfault_analysis: {
      ok = run_hardfault_analysis()
    }

    case .help: {
      cmdline.handle_help_command(cmd.help, is_cli)
    }

    case .init: {
      ok = run_init(cmd.init)
    }

    case .run: {
      ok = run_run(cmd.run)
    }

    case .stlib_build: {
      ok = run_stlib_build(&cmd.stlib_build)
    }

    case .stlib_sim_tests: {
      ok = run_stlib_sim_tests()
    }

    case .uart: {
      ok = run_uart(cmd.uart.port, cmd.uart.baud, cmd.uart.uart_tool)
    }

    case .validor: {
      ok = run_validator()
    }

    case .version: {
      fmt.printfln("%s v%s", os.args[0], common.HYPER_VERSION)
    }
  }

  return ok
}
