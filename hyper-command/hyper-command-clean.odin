#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:fmt"
import "core:os"
import "core:strings"
import "core:mem"

import cmdline "../hyper-cmdline"
import common "../hyper-common"

run_clean :: proc(clean: ^cmdline.Hyper_CleanCommand) -> bool
{
  defer free_all(context.temp_allocator)

  ok := true
  out_dir, _ := os.join_path({common.REPO_ROOT, "out"}, context.temp_allocator)
  build_dir, _ := os.join_path({out_dir, "build"}, context.temp_allocator)

  has_flags := clean.all || clean.preset != "" || clean.cube || clean.pch || clean.examples
  if !has_flags {
    ok = clean_dir(build_dir, clean.dry_run)
  } else if clean.all {
    ok = clean_dir(out_dir, clean.dry_run)
    ok &= clean_cube(clean.dry_run)
  } else {
    if clean.preset != "" {
      preset_dir, _ := os.join_path({build_dir, clean.preset}, context.temp_allocator)
      ok &= clean_dir(preset_dir, clean.dry_run)
    }
    if clean.examples {
      examples_dir, _ := os.join_path({build_dir, "examples"}, context.temp_allocator)
      ok &= clean_dir(examples_dir, clean.dry_run)
    }
    if clean.pch {
      ok &= clean_pch(out_dir, clean.dry_run)
    }
    if clean.cube {
      ok &= clean_cube(clean.dry_run)
    }
  }

  return ok
}

measure_dir :: proc(path: string) -> i64
{
  if !os.is_dir(path) {
    return 0
  }
  w := os.walker_create(path)
  defer os.walker_destroy(&w)
  total_size: i64 = 0
  for info in os.walker_walk(&w) {
    if info.type == .Directory {
      if info.name == ".git" {
        os.walker_skip_dir(&w)
      }
      continue
    }
    if info.type == .Symlink {
      continue
    }
    total_size += info.size
  }
  return total_size
}

format_size :: proc(byteSize: i64) -> string
{
  bytes := f64(byteSize)
  if byteSize >= mem.Gigabyte {
    return fmt.tprintf("%.2f GB (%.1f MB)", bytes / mem.Gigabyte, bytes / mem.Megabyte)
  }
  if byteSize >= mem.Megabyte {
    return fmt.tprintf("%.2f MB", bytes / mem.Megabyte)
  }
  if byteSize >= mem.Kilobyte {
    return fmt.tprintf("%.1f KB", bytes / mem.Kilobyte)
  }
  return fmt.tprintf("%d B", byteSize)
}

clean_dir :: proc(path: string, dry_run: bool) -> bool
{
  if !os.is_dir(path) {
    common.print_note(fmt.tprintf("Nothing to clean: %s (not found)", path), .Info)
    return true
  }
  size := measure_dir(path)
  if dry_run {
    common.print_note(fmt.tprintf("[dry-run] Would delete %s (%s)", path, format_size(size)), .Info)
    return true
  }
  err := os.remove_all(path)
  if err != nil {
    common.print_note(fmt.tprintf("Failed to delete %s: %v", path, err), .Wrong)
    return false
  }

  common.print_note(fmt.tprintf("Deleted %s — freed %s", path, format_size(size)), .Ok)
  return true
}

clean_pch :: proc(out_dir: string, dry_run: bool) -> bool
{
  if !os.is_dir(out_dir) {
    common.print_note(fmt.tprintf("Nothing to clean: %s (not found)", out_dir), .Info)
    return true
  }
  w := os.walker_create(out_dir)
  defer os.walker_destroy(&w)
  total_size: i64 = 0
  paths := make([dynamic]string, context.temp_allocator)
  for info in os.walker_walk(&w) {
    if info.type == .Directory {
      if info.name == ".git" {
        os.walker_skip_dir(&w)
      }
      continue
    }
    if info.type == .Symlink {
      continue
    }
    if strings.has_suffix(info.name, ".gch") {
      append(&paths, strings.clone(info.fullpath, context.temp_allocator))
      total_size += info.size
    }
  }
  if len(paths) == 0 {
    common.print_note(fmt.tprintf("No .gch files found in %s", out_dir), .Info)
    return true
  }
  if dry_run {
    common.print_note(fmt.tprintf("[dry-run] Would delete %d .gch file(s) in %s (%s)", len(paths), out_dir, format_size(total_size)), .Info)
    return true
  }
  ok := true
  for p in paths {
    err := os.remove(p)
    if err != nil {
      common.print_note(fmt.tprintf("Failed to delete %s: %v", p, err), .Wrong)
      ok = false
    }
  }
  if ok {
    common.print_note(fmt.tprintf("Deleted %d .gch file(s) — freed %s", len(paths), format_size(total_size)), .Ok)
  }
  return ok
}

clean_cube :: proc(dry_run: bool) -> bool
{
  cube_dir, _ := os.join_path({common.STLIB_ROOT, "STM32CubeH7"}, context.temp_allocator)
  if !os.is_dir(cube_dir) {
    common.print_note("STM32CubeH7 not found (skipping --cube)", .Info)
    return true
  }
  needed_dirs := []string{
    "Drivers/CMSIS/Device/ST/STM32H7xx",
    "Drivers/CMSIS/Include",
    "Drivers/CMSIS/Core_A",
    "Drivers/STM32H7xx_HAL_Driver",
    "Drivers/BSP/Components/lan8742",
    "Middlewares/Third_Party/LwIP",
  }
  before := measure_dir(cube_dir)
  if dry_run {
    keep: i64 = 0
    for dir in needed_dirs {
      current_dir, _ := os.join_path({cube_dir, dir}, context.temp_allocator)
      keep += measure_dir(current_dir)
    }
    freed := max(before - keep, 0)
    common.print_note(fmt.tprintf("[dry-run] Would sparse-checkout STM32CubeH7 (%s)", cube_dir), .Info)
    common.print_detail("current size", format_size(before))
    common.print_detail("would keep (6 dirs)", format_size(keep))
    common.print_detail("would free", format_size(freed))
    return true
  }
  git_path := common.command_path("git", context.temp_allocator)
  if git_path == "" {
    common.print_note("git not found in PATH", .Wrong)
    return false
  }
  args := make([dynamic]string, context.temp_allocator)
  append(&args, git_path, "sparse-checkout", "set", "--cone", "--skip-checks")
  for dir in needed_dirs {
    append(&args, dir)
  }
  state := common.run_command(args[:], cwd = cube_dir)
  if state.exit_code != 0 {
    common.print_note(fmt.tprintf("git sparse-checkout failed with exit code %d", state.exit_code), .Wrong)
    return false
  }
  after := measure_dir(cube_dir)
  freed := max(before - after, 0)
  common.print_note(fmt.tprintf("Cleaned STM32CubeH7 (%s) — freed %s", cube_dir, format_size(freed)), .Ok)
  return true
}