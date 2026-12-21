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

run_examples :: proc(examples: ^cmdline.Hyper_ExamplesCommand) -> bool
{
  if !common.ensure_file(common.BUILD_EXAMPLE_SCRIPT, "build-example helper") {
    return false
  }

  // TODO: replace examples script...
  if examples.subcommand == .list {
    common.print_action("Examples", {{"mode", "list"}})
    common.run_command({common.BUILD_EXAMPLE_SCRIPT, "--list"})
  } else if examples.subcommand == .tests {
    if examples.example == "" {
      fmt.printfln("Missing example flag, required if using %s examples tests", os.args[0])
      return false
    }
    common.print_action("Examples", {
      {"mode", "tests"},
      {"example", examples.example},
    })
    common.run_command({common.BUILD_EXAMPLE_SCRIPT, "--list-tests", examples.example})
  }
  return true
}
