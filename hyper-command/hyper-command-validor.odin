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
  paths := []string{
    "Core", "Inc", "Code_Generation", "JSON_ADE", ".github", "workflows", "scripts", "adj-tester", "main.py",
  }

  marivel, err := os.join_path(paths, context.temp_allocator)

  if err != nil {
    fmt.eprintln("Could not join path to ADJ validator (Marivel)")
    fmt.eprintfln("Tried to join paths: %v", paths)
    return false
  }
  
  if !os.exists(marivel) {
    paths = []string{
      "Core", "Inc", "Code_Generation", "ADJ", ".github", "workflows", "scripts", "adj-tester", "main.py",
    }
    
    marivel, err = os.join_path(paths, context.temp_allocator)
    
    if err != nil {
      fmt.eprintln("Could not join path to ADJ validator (Marivel)")
      fmt.eprintfln("Tried to join paths: %v", paths)
      return false
    }
  }

  status := common.run_command({"python", marivel})
  return status.exit_code == 0
}
