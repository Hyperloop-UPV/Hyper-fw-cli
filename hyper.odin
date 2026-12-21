#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper

import "core:os"
import "core:fmt"
import "core:mem"

import cmdline "hyper-cmdline"
import command "hyper-command"
import common "hyper-common"
import platform "hyper-platform"

main :: proc()
{
  if ODIN_DEBUG {
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		context.allocator = mem.tracking_allocator(&track)

		defer {
			if len(track.allocation_map) > 0 {
				fmt.eprintf("=== %v allocations not freed: ===\n", len(track.allocation_map))
				for _, entry in track.allocation_map {
					fmt.eprintf("- %v bytes @ %v\n", entry.size, entry.location)
				}
			}
			mem.tracking_allocator_destroy(&track)
		}
	}

  platform.init()
  common.setup_globals()
  defer common.free_all_globals()

  opts: cmdline.Hyper_Options
  if !cmdline.parse(&opts, os.args, in_cli = false) {
    os.exit(1)
  }

  if !((opts.command == .version) && opts.version.quiet) {
    platform.write_console_unicode(common.HELP_BANNER)
    fmt.println()
  }

  ok := command.run_hyper_command(&opts, is_cli = false)
  if !ok {
    os.exit(1)
  }
}
