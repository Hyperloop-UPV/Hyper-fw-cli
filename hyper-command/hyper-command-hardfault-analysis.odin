#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import common "../hyper-common"

run_hardfault_analysis :: proc() -> bool
{
  if !common.ensure_file(common.HARD_FAULT_ANALYSIS_SCRIPT, "hard fault analysis helper") {
    return false
  }
  common.print_action("Hard Fault Analysis", {
    {"script", common.HARD_FAULT_ANALYSIS_SCRIPT},
    {"elf", common.LATEST_ELF},
  })
  status := common.run_command({"python3", common.HARD_FAULT_ANALYSIS_SCRIPT}, cwd = common.REPO_ROOT)
  if status.exit_code == 0 {
    common.print_note("hard fault analysis completed", .Ok)
  } else {
    common.print_note("hard fault analysis failed", .Wrong)
  }
  return status.exit_code == 0
}
