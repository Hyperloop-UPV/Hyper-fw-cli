#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:os"
import "core:fmt"

import common "../hyper-common"

run_validator :: proc() -> bool
{
  marivel, err := os.join_path({
    "Core", "Inc", "Code_Generation", "JSON_ADE", ".github", "workflows", "scripts", "adj-tester", "main.py",
  }, context.temp_allocator)
  if err != nil {
    fmt.eprintln("Could not join path to ADJ validator (Marivel)")
    return false
  }

  status := common.run_command({"python", marivel})
  return status.exit_code == 0
}
