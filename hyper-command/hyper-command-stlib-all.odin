#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:fmt"

import cmdline "../hyper-cmdline"
import common "../hyper-common"

run_stlib_build :: proc(stlib_build: ^cmdline.Hyper_StlibBuildCommand) -> bool
{
  if stlib_build.preset == "" {
    fmt.eprintfln("Missing preset flag")
    return false
  }

  common.ensure_file(common.STLIB_BUILD_SCRIPT, "ST-LIB build helper")
  common.print_action("ST-LIB Build", {
    {"preset", stlib_build.preset},
    {"tests", "yes" if stlib_build.run_tests else "no"},
  })
  cmd := make([dynamic]string, context.temp_allocator)
  append(&cmd, "python3", common.STLIB_BUILD_SCRIPT, "--preset", stlib_build.preset)
  if stlib_build.run_tests {
    append(&cmd, "--run-tests")
  }
  status := common.run_command(cmd[:], cwd = common.STLIB_ROOT)
  if status.exit_code == 0 {
    common.print_note("ST-LIB build completed", .Ok)
  } else {
    common.print_note("ST-LIB build failed", .Wrong)
  }
  return status.exit_code == 0
}

run_stlib_sim_tests :: proc() -> bool
{
  common.ensure_file(common.STLIB_SIM_TESTS_SCRIPT, "ST-LIB simulator test helper")
  common.print_action("ST-LIB Sim Tests", {
    {"script", common.STLIB_SIM_TESTS_SCRIPT},
  })
  status := common.run_command({common.STLIB_SIM_TESTS_SCRIPT}, cwd = common.STLIB_ROOT)
  if status.exit_code == 0 {
    common.print_note("ST-LIB sim tests completed", .Ok)
  } else {
    common.print_note("ST-LIB sim tests failed", .Wrong)
  }
  return status.exit_code == 0
}
