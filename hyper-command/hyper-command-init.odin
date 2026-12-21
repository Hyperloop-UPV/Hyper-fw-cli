#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_command

import "core:os"
import "core:fmt"
import "core:time"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:text/regex"

import cmdline "../hyper-cmdline"
import common "../hyper-common"

ToolStatus :: struct {
  path: string,
  version_line: string,
  clt_version: string,
}

version_is_greater_eq :: proc(v, req: string) -> bool
{
  v_parts, _ := strings.split(v, ".", context.temp_allocator)
  req_parts, _ := strings.split(req, ".", context.temp_allocator)

  count_parts := i32(min(len(v_parts), len(req_parts)))
  for i: i32 = 0; i < count_parts; i += 1 {
    n, n_req: int
    ok: bool

    n, ok = strconv.parse_int(v_parts[i])
    if !ok {
      fmt.eprintfln("Could not parse int from version nº '%s' part '%s'", v, v_parts[i])
      return false
    }

    n_req, ok = strconv.parse_int(req_parts[i])
    if !ok {
      fmt.eprintfln("Could not parse int from required version nº '%s' part '%s'", req, req_parts[i])
      return false
    }

    // version is not greater than required, error message expected when calling this function
    if n < n_req {
      return false
    }
  }

  return true
}

clt_root_candidates :: proc(version: string = "") -> [dynamic]string
{
  version_patterns := make([dynamic]string, context.temp_allocator)
  candidates := make([dynamic]string, context.allocator)
  defer delete(candidates)
  if common.DEFAULT_CLT_ROOT != "" {
    path, err := os.get_absolute_path(common.DEFAULT_CLT_ROOT, context.allocator)
    if err != nil {
      fmt.eprintfln("Could not get abs path of %s: %v", common.DEFAULT_CLT_ROOT, err)
      return candidates
    }
    append(&candidates, strings.clone(path, context.allocator))
  }

  if version != "" {
    append(&version_patterns, version)
  }

  for ver in version_patterns {
    suffixes: [8]string
    if ver != "" {
      suffixes[0] = fmt.tprintf("STM32CubeCLT_%s", ver)
      suffixes[1] = fmt.tprintf("STM32CubeCLT-%s", ver)
      suffixes[2] = fmt.tprintf("stm32cubeclt_%s", ver)
      suffixes[3] = fmt.tprintf("stm32cubeclt-%s", ver)
      when ODIN_OS == .Darwin || ODIN_OS == .Linux {
        suffixes[4] = fmt.tprintf("STM32CubeCLT_%s*", ver)
        suffixes[5] = fmt.tprintf("STM32CubeCLT-%s*", ver)
        suffixes[6] = fmt.tprintf("stm32cubeclt_%s*", ver)
        suffixes[7] = fmt.tprintf("stm32cubeclt-%s*", ver)
      }
    }

    when ODIN_OS == .Darwin || ODIN_OS == .Linux {
      home_dir, _ := os.user_home_dir(context.temp_allocator)
      home_ST, _ := os.join_path({home_dir, "ST"}, context.temp_allocator)
      home_st, _ := os.join_path({home_dir, "st"}, context.temp_allocator)
      // NOTE: the .deb bundle installs to lowercase /opt/st/stm32cubeclt_X.Y.Z,
      // so both capitalizations must be searched (Linux globs are case-sensitive).
      base_dirs := []string{"/opt/ST", "/opt/st", home_dir, home_ST, home_st}
      for base_dir in base_dirs {
        if !os.is_dir(base_dir) {
          continue
        }
        if ver != "" {
          for suffix in suffixes {
            if suffix == "" {
              continue
            }
            path, _ := os.join_path({base_dir, suffix}, context.temp_allocator)
            paths, _ := os.glob(path, context.allocator)
            append(&candidates, ..paths[:])
          }
        } else {
          patterns := []string{"STM32CubeCLT_*", "STM32CubeCLT-*", "stm32cubeclt_*", "stm32cubeclt-*"}
          for pattern in patterns {
            path, _ := os.join_path({base_dir, pattern}, context.temp_allocator)
            paths, _ := os.glob(path, context.allocator)
            append(&candidates, ..paths[:])
          }
        }
      }
    } else {
      program_files: string
      common.getenv(&program_files, "ProgramFiles", "C:\\Program Files", context.temp_allocator)
      stm_stmcube_path, _ := os.join_path({program_files, "STMicroelectronics", "STM32Cube"}, context.temp_allocator)
      stm_path, _ := os.join_path({program_files, "STMicroelectronics"}, context.temp_allocator)
      base_dirs := []string {
        stm_stmcube_path,
        stm_path,
        "C:\\ST",
      }
      for base_dir in base_dirs {
        if !os.is_dir(base_dir) {
          continue
        }
        underscorepath, dashpath: string
        if ver != "" {
          underscorepath = fmt.tprintf("STM32CubeCLT_%s*", ver)
          dashpath = fmt.tprintf("STM32CubeCLT-%s*", ver)
        } else {
          underscorepath = "STM32CubeCLT_*"
          dashpath = "STM32CubeCLT-*"
        }
        base_plus_underscore, _ := os.join_path({base_dir, underscorepath}, context.temp_allocator)
        paths, err := os.glob(base_plus_underscore, context.allocator)
        if err == nil {
          append(&candidates, ..paths[:])
        }

        base_plus_dashpath, _ := os.join_path({base_dir, dashpath}, context.temp_allocator)
        paths, err = os.glob(base_plus_dashpath, context.allocator)
        if err == nil {
          append(&candidates, ..paths[:])
        }
      }
    }
  }

  unique: [dynamic]string
  for candidate in candidates {
    resolved, err := os.clean_path(candidate, context.allocator)
    if err != nil || !os.exists(resolved) {
      continue
    }

    if slice.contains(unique[:], resolved) {
      continue
    }
    append(&unique, resolved)
  }

  return unique
}

parse_clt_version_from_path :: proc(path: string) -> string
{
  @static clt_version_regex: ^regex.Regular_Expression
  if len(path) == 0 {
    return ""
  }
  if clt_version_regex == nil {
    @static reg: regex.Regular_Expression
    reg_err: regex.Error
    reg, reg_err = regex.create(`STM32CubeCLT[_-](\d+\.\d+\.\d+)`, {.Case_Insensitive})
    if reg_err != nil {
      fmt.eprintfln("Could not create regex for clt version: %v", reg_err)
      return ""
    }
    clt_version_regex = &reg
  }
  capture, ok := regex.match_and_allocate_capture(clt_version_regex^, path)
  defer regex.destroy_capture(capture)
  if ok {
    return capture.groups[1] if len(capture.groups) >= 2 else capture.groups[0]
  }
  return ""
}

inspect_tool :: proc(name: string, version_args: []string, version_pattern: string) -> ToolStatus
{
  path := common.command_path(name)
  version_line := ""
  if len(path) != 0 && len(version_args) != 0 {
    cmd := make([dynamic]string, context.temp_allocator)
    append(&cmd, path)
    append(&cmd, ..version_args[:])
    version_line = common.read_command_first_line(cmd[:], version_pattern)
  }

  return ToolStatus{
    path = path,
    version_line = version_line,
    clt_version = parse_clt_version_from_path(path),
  }
}

infer_clt_root_from_tool :: proc(path: string, allocator := context.allocator) -> string
{
  @static clt_root_infer_regex: ^regex.Regular_Expression
  if len(path) == 0 {
    return ""
  }
  if clt_root_infer_regex == nil {
    @static reg: regex.Regular_Expression
    reg_err: regex.Error
    reg, reg_err = regex.create(`STM32CubeCLT[_-]\d+\.\d+\.\d+`, {.Case_Insensitive})
    if reg_err != nil {
      fmt.eprintfln("Could not create regex for clt root infer: %v", reg_err)
      return strings.clone("", allocator)
    }
    clt_root_infer_regex = &reg
  }

  resolved, _ := os.get_absolute_path(path, context.temp_allocator)
  parent := os.dir(resolved)
  capture, ok := regex.match_and_allocate_capture(clt_root_infer_regex^, path)
  defer regex.destroy_capture(capture)
  if ok {
    return strings.clone(parent, allocator)
  }
  return strings.clone("", allocator)
}

clt_tool_status :: proc(relpath: string, version_args: []string, version_pattern: string) -> ToolStatus
{
  root_candidates := clt_root_candidates(common.DEFAULT_REQUIRED_CLT_VERSION)
  defer {
    for candidate in root_candidates {
      delete(candidate)
    }
    delete(root_candidates)
  }

  for root in root_candidates {
    tool_path, err := os.join_path({root, relpath}, context.allocator)
    if err != nil {
      fmt.eprintfln("Could not join path: {%s, %s}: %v", root, relpath, err)
      return ToolStatus{}
    }
    if os.is_file(tool_path) {
      cmd := make([dynamic]string, context.temp_allocator)
      append(&cmd, tool_path)
      append(&cmd, ..version_args[:])
      version_line := common.read_command_first_line(cmd[:], version_pattern)
      return ToolStatus{
        path = tool_path,
        version_line = version_line,
        clt_version = parse_clt_version_from_path(root),
      }
    }
  }

  path_status := inspect_tool(relpath, version_args, version_pattern)
  inferred_root := infer_clt_root_from_tool(path_status.path)
  if len(inferred_root) != 0 {
    path_status.clt_version = parse_clt_version_from_path(inferred_root)
  }
  if path_status.path == "" {
    // Fall back to the bare binary name so distro packages (e.g. apt's
    // arm-none-eabi-gcc) are reported instead of "not found".
    // CLT version stays empty, so the version check still fails honestly.
    base := relpath
    for i := len(relpath) - 1; i >= 0; i -= 1 {
      if relpath[i] == '/' || relpath[i] == '\\' {
        base = relpath[i+1:]
        break
      }
    }
    if base != relpath {
      base_status := inspect_tool(base, version_args, version_pattern)
      if base_status.path != "" {
        inferred := infer_clt_root_from_tool(base_status.path)
        if len(inferred) != 0 {
          base_status.clt_version = parse_clt_version_from_path(inferred)
        }
        return base_status
      }
    }
  }
  return path_status
}

inspect_clt :: proc() -> (ToolStatus, ToolStatus, string)
{
  arm_gcc := clt_tool_status("GNU-tools-for-STM32/bin/arm-none-eabi-gcc", {"--version"}, "arm-none-eabi-gcc")
  programmer := clt_tool_status("STM32CubeProgrammer/bin/STM32_Programmer_CLI", {"--version"}, "version")
  clt_version := arm_gcc.clt_version
  if clt_version == "" {
    clt_version = programmer.clt_version
  }

  if clt_version == "" {
    root_candidates := clt_root_candidates()
    defer delete(root_candidates)
    for root in root_candidates {
      clt_version = parse_clt_version_from_path(root)
      if clt_version != "" {
        clt_version = strings.clone(clt_version, context.allocator)
        break
      }
    }
  }

  return arm_gcc, programmer, clt_version
}

installer_matches_version :: proc(path, version: string) -> bool
{
  lower := strings.to_lower(path, context.temp_allocator)
  if !strings.contains(lower, "stm32cubeclt") {
    return false
  }

  version_dash, _ := strings.replace(version, ".", "-", -1, context.temp_allocator)
  version_underscore, _ := strings.replace(version, ".", "_", -1, context.temp_allocator)
  installer_version_names := []string{
    version,
    version_dash,
    version_underscore,
  }

  for ver in installer_version_names {
    if strings.contains(lower, ver) {
      return true
    }
  }
  return false
}

get_clt_installer_candidates :: proc(version: string) -> [dynamic]string
{
  home_dir, os_err := os.user_home_dir(context.temp_allocator)
  if os_err != nil {
    fmt.eprintfln("Could not get user home dir: %v", os_err)
    return nil
  }
  cwd, _ := os.get_working_directory(context.temp_allocator)
  downloads_dir, _ := os.join_path({home_dir, "Downloads"}, context.temp_allocator)
  desktop_dir, _ := os.join_path({home_dir, "Desktop"}, context.temp_allocator)
  directories := []string{
    common.REPO_ROOT,
    cwd,
    downloads_dir,
    desktop_dir,
  }
  
  candidates: [dynamic]string
  seen := make([dynamic]string, context.temp_allocator)
  for dir in directories {
    resolved: string
    resolved, os_err = os.get_absolute_path(dir, context.temp_allocator)
    if os_err != nil || !os.is_dir(resolved) {
      continue
    }
    if slice.contains(seen[:], resolved) {
      continue
    } else {
      append(&seen, resolved)
    }

    f, open_err := os.open(resolved)
    if open_err != nil {
      fmt.eprintfln("Could not read %s directory: %v", resolved, open_err)
      continue
    }
    defer os.close(f)

    it := os.read_directory_iterator_create(f)
    defer os.read_directory_iterator_destroy(&it)

    for entry_info in os.read_directory_iterator(&it) {
      if path, err := os.read_directory_iterator_error(&it); err != nil {
        fmt.eprintfln("Could not read %s: %v", path, err)
        continue
      }

      if entry_info.type != .Regular {
        continue
      }

      if installer_matches_version(entry_info.fullpath, version) {
        append(&candidates, strings.clone(entry_info.fullpath, context.allocator))
      }
    }
  }

  sort_time_less :: proc(i, j: string) -> bool
  {
    time_i, err_i := os.modification_time_by_path(i)
    if err_i != nil {
      return false
    }

    time_j, err_j := os.modification_time_by_path(j)
    if err_j != nil {
      return true
    }

    return i64(time.diff(time_i, time_j)) < 0
  }

  slice.reverse_sort_by(candidates[:], sort_time_less)
  return candidates
}

maybe_download_clt_installer :: proc(version: string) -> string
{
  if common.DEFAULT_CLT_DOWNLOAD_URL == "" {
    return ""
  }

  suffix := os.ext(common.DEFAULT_CLT_DOWNLOAD_URL)
  if suffix == "" {
    suffix = ".bin"
  }
  download_dir, _ := os.join_path({common.REPO_ROOT, "out", "downloads"}, context.temp_allocator)
  err := os.make_directory_all(download_dir)
  if err != nil {
    fmt.eprintfln("Could not make clt installer directory: %v", err)
    return ""
  }

  destination, _ := os.join_path({download_dir, fmt.tprintf("stm32cubeclt-%s%s", version, suffix)}, context.temp_allocator)
  common.print_detail("download url", common.DEFAULT_CLT_DOWNLOAD_URL)
  common.print_detail("download dest", destination)

  if !common.download_file(common.DEFAULT_CLT_DOWNLOAD_URL, destination) {
    return ""
  }
  return destination
}

prepare_clt_installers :: proc(installer: string) -> (installers: [dynamic]string, cleanup_dir: string)
{
  file_less_than_cubeclt :: proc(i, j: string) -> bool {
    i_lower, _ := strings.to_lower(i, context.temp_allocator)
    j_lower, _ := strings.to_lower(j, context.temp_allocator)

    stm_i := strings.contains(i_lower, "stm32cubeclt")
    stm_j := strings.contains(i_lower, "stm32cubeclt")

    if stm_i != stm_j {
      return stm_i
    }

    return i_lower < j_lower
  }

  when ODIN_OS == .Darwin {
    ext_lower, _ := strings.to_lower(os.ext(installer), context.temp_allocator)
    if ext_lower == ".pkg" {
      append(&installers, installer)
      return
    }

    if (!strings.ends_with(installer, ".tar.gx") && !strings.ends_with(installer, ".tgz") &&
        ext_lower != ".zip")
    {
      fmt.eprintfln("Unsupported macOS STM32CubeCLT installer: %s", installer)
      return
    }

    cleanup_dir, _ = os.make_directory_temp(".", "hyper-clt-macos-", context.temp_allocator)
    if ext_lower == ".zip" {
      if !common.extract_all_from_zip(installer, cleanup_dir) {
        fmt.eprintfln("Could not unzip %s. Terminating program...", installer)
        return
      }

      pkg_paths, _ := os.join_path({cleanup_dir, "*.pkg"}, context.temp_allocator)
      pkgs, _ := os.glob(pkg_paths, context.temp_allocator)
      if len(pkgs) == 0 {
        pkg_paths, _ = os.join_path({cleanup_dir, "*"}, context.temp_allocator)
        nested_archives := make([dynamic]string, context.temp_allocator)
        targz_paths, _ := os.glob(fmt.tprintf("%s.tar.gz", pkg_paths), context.temp_allocator)
        tgz_paths, _ := os.glob(fmt.tprintf("%s.tar.gz", pkg_paths), context.temp_allocator)
        append(&nested_archives, ..targz_paths[:])
        append(&nested_archives, ..tgz_paths[:])

        if len(nested_archives) == 0 {
          fmt.eprintfln("No .pkg, .tar.gz or .tgz files found in %s", installer)
          return
        }

        slice.sort_by(nested_archives[:], file_less_than_cubeclt)

        for archive in nested_archives {
          if !common.extract_all_from_tar(archive, cleanup_dir) {
            fmt.eprintfln("Could not extract %s to %s", archive, cleanup_dir)
            return
          }
        }

        pkgs, _ = os.glob(pkg_paths, context.temp_allocator)
      }

      if len(pkgs) == 0 {
        fmt.eprintfln("No .pkg files found in %s", installer)
        return nil, ""
      }

      slice.sort_by(pkgs[:], proc(i, j: string) -> bool {
        i_lower, _ := strings.to_lower(i, context.temp_allocator)
        j_lower, _ := strings.to_lower(j, context.temp_allocator)

        stm_i := strings.contains(i_lower, "st-link")
        stm_j := strings.contains(i_lower, "st-link")

        if stm_i != stm_j {
          return stm_i
        }

        return i_lower < j_lower
      })

      for p in pkgs {
        append(&installers, strings.clone(p, context.allocator))
      }
      return
    }
  }

  when ODIN_OS == .Windows {
    ext_lower, _ := strings.to_lower(os.ext(installer), context.temp_allocator)
    if ext_lower == ".exe" {
      append(&installers, installer)
      return
    }
    if ext_lower != ".zip" {
      fmt.eprintfln("Unsupported Windows STM32CubeCLT installer %s", installer)
      return nil, ""
    }

    tmpdir, _ := os.make_directory_temp(".", "hyper-clt-windows-", context.temp_allocator)
    if !common.extract_all_from_zip(installer, tmpdir) {
      fmt.eprintfln("Could not unzip %s. Terminating program...", installer)
      return nil, ""
    }

    executable_paths, _ := os.join_path({tmpdir, "*.exe"}, context.temp_allocator)
    executables, _ := os.glob(executable_paths, context.allocator)
    if len(executables) == 0 {
      fmt.eprintfln("No executable files found in %s", installer)
    }
    slice.sort_by(executables, file_less_than_cubeclt)
    
    append(&installers, ..executables[:])
    cleanup_dir = tmpdir
    return
  }

  when ODIN_OS == .Linux {
    if !strings.ends_with(installer, ".sh") {
      fmt.eprintfln("Unsupported Linux STM32CubeCLT installer %s", installer)
      return
    }

    append(&installers, installer)
    return
  }

  return
}

run_clt_installer :: proc(installer: string) -> bool
{
  status: os.Process_State
  when ODIN_OS == .Darwin {
    status = common.run_command({"sudo", "installer", "-pkg", installer, "-target", "/"})
  } else when ODIN_OS == .Windows {
    status = common.run_command({installer})
  } else when ODIN_OS == .Linux {
    status = common.run_command({"sudo", "sh", installer})
  }
  return status.exit_code == 0
}

ensure_required_clt :: proc() -> bool
{
  arm_gcc, programmer, clt_version := inspect_clt()
  if version_is_greater_eq(clt_version, common.DEFAULT_REQUIRED_CLT_VERSION) {
    common.print_action("STM32CubeCLT", {{"version", clt_version}, {"status", "ready"}})
    if arm_gcc.path != "" {
      common.print_detail("arm gcc", arm_gcc.path)
    }
    if programmer.path != "" {
      common.print_detail("programmer", programmer.path)
    }
    common.print_note("required STM32CubeCLT is already installed", .Ok)
    return true
  }

  common.print_action("STMCubeCLT", {
    {"expected at least", common.DEFAULT_REQUIRED_CLT_VERSION},
    {"detected", clt_version if clt_version != "" else "missing"},
    {"host", ODIN_OS_STRING},
  })

  installer: string
  if common.DEFAULT_CLT_INSTALLER != "" {
    installer, _ = os.get_absolute_path(common.DEFAULT_CLT_INSTALLER, context.allocator)
  } else {
    candidates := get_clt_installer_candidates(common.DEFAULT_REQUIRED_CLT_VERSION)
    defer delete(candidates)
    if len(candidates) != 0 {
      installer = candidates[0]
    } else {
      installer = maybe_download_clt_installer(common.DEFAULT_REQUIRED_CLT_VERSION)
    }
  }

  if len(installer) == 0 {
    fmt.eprintfln(
      "STM32CubeCLT installer not found. Download the official installer for\n" +
      "%s from %s\n" +
      "(release note: %s) and place it in ~/Downloads,\n" +
      "or set HYPER_STM32CLT_INSTALLER to the installer path,\n" +
      "or set HYPER_STM32CLT_DOWNLOAD_URL to a direct installer URL.\n",
      common.DEFAULT_REQUIRED_CLT_VERSION,
      common.CLT_PRODUCT_PAGE,
      common.CLT_RELEASE_NOTE,
    )
    return false
  }
  defer delete(installer)

  common.print_detail("installer", installer)
  installers, cleanup_dir := prepare_clt_installers(installer)
  fail := false
  for inst in installers {
    common.print_detail("install step", inst)
    if !run_clt_installer(inst) {
      fmt.eprintfln("Could not run install step %s correctly", inst)
      fail = true
    }
  }
  if cleanup_dir != "" { os.remove_all(cleanup_dir) }
  if fail { return false }

  _, _, installed_version := inspect_clt()
  if version_is_greater_eq(installed_version, common.DEFAULT_REQUIRED_CLT_VERSION) {
    fmt.eprintfln("STM32CubeCLT installation completed but detected version is %s",
                  installed_version if installed_version != "" else "missing")
    return false
  }
  common.print_note(fmt.tprintf("STM32CubeCLT %s installed", common.DEFAULT_REQUIRED_CLT_VERSION), .Ok)
  return true
}

uv_install_url :: proc() -> string
{
  if common.DEFAULT_UV_VERSION != "" {
    return fmt.tprintf("https://astral.sh/uv/%s/install.sh", common.DEFAULT_UV_VERSION)
  }
  return "https://astral.sh/uv/install.sh"
}

ensure_uv :: proc() -> string
{
  uv_path := uv_executable_path()
  if uv_path != "" {
    version_line := common.read_command_first_line({uv_path, "--version"})
    common.print_action("uv", {{"status", "ready"}})
    common.print_detail("binary", uv_path)
    if version_line != "" {
      common.print_detail("version", version_line)
    }
    common.print_note("uv is available", .Ok)
    return uv_path
  }

  common.print_action("uv", {
    {"status", "installing"},
    {"host", ODIN_OS_STRING},
  })

  when ODIN_OS == .Windows {
    cmd := []string{"powershell", "-ExecutionPolicy", "ByPass", "-c", "irm https://astral.sh/uv/install.ps1 | iex"}
    status := common.run_command(cmd)
    if status.exit_code != 0 {
      common.print_note("uv install failed", .Wrong)
      return ""
    } else {
      common.print_note("uv install succeeded", .Ok)
      common.print_note("please rerun the program from a new command prompt to use the new PATH", .Warn)
      os.exit(0)
    }
    return ""
  }

  install_url := uv_install_url()
  common.print_detail("source", install_url)

  tmpdir, _ := os.make_directory_temp(".", "hyper-uv-install-", context.temp_allocator)
  script_name := "install.sh"
  installer, _ := os.join_path({tmpdir, script_name}, context.temp_allocator)
  common.download_file(install_url, installer)
  state := common.run_command({"sh", installer}, env = {"UV_NO_MODIFY_PATH=1"})
  os.remove_all(tmpdir)
  if state.exit_code != 0 {
    fmt.eprintfln("Failed to install uv. Exit code: %d", state.exit_code)
    return ""
  }

  uv_path = uv_executable_path()
  if uv_path == "" {
    fmt.eprintfln("uv installation completed but the binary is still not visible. See %s", common.UV_INSTALL_PAGE)
    return ""
  }

  version_line := common.read_command_first_line({uv_path, "--version"})
  common.print_detail("binary", uv_path)
  if version_line != "" {
    common.print_detail("version", version_line)
  }
  common.print_note("uv installed", .Ok)
  return uv_path
}

virtual_python_path :: proc(virt_dir: string, allocator := context.temp_allocator) -> string
{
  when ODIN_OS == .Windows {
    path, _ := os.join_path({common.REPO_ROOT, virt_dir, "Scripts", "python.exe"}, context.temp_allocator)
    if os.exists(path) {
      return strings.clone(path, allocator)
    }
    path, _ = os.join_path({common.REPO_ROOT, virt_dir, "bin", "python.exe"}, context.temp_allocator)
    if os.exists(path) {
      return strings.clone(path, allocator)
    }
    fmt.eprintfln("Could not find virtual python path in {{%s, %s, Scripts|bin, python.exe}}", common.REPO_ROOT, virt_dir)
    return strings.clone("", allocator)
  } else {
    path, _ := os.join_path({common.REPO_ROOT, virt_dir, "bin", "python"}, allocator)
    return path
  }
}

setup_python_env_with_uv :: proc(uv_path: string)
{
  venv_path, _ := os.join_path({common.REPO_ROOT, "virtual"}, context.temp_allocator)
  requirements_path, _ := os.join_path({common.REPO_ROOT, "requirements.txt"}, context.temp_allocator)
  common.print_action("Python Env", {
    {"tool", "uv"},
    {"venv", venv_path},
  })
  python_path := virtual_python_path("virtual")
  if os.exists(python_path) {
    common.print_note("virtual environment already exists, skipping creation", .Info)
  } else {
    common.run_command({uv_path, "venv", venv_path})
    python_path = virtual_python_path("virtual")
  }
  common.run_command({uv_path, "pip", "install", "--python", python_path, "-r", requirements_path})
  common.print_note("python environment ready", .Ok)
}

init_repo :: proc() -> bool
{
  // init.sh
  gitmodules_cmd := []string{"git", "config", "--file", ".gitmodules", "--get-regexp", "path"}
  state, stdout, stderr, err := os.process_exec({command = gitmodules_cmd}, context.temp_allocator)
  if err != nil {
    fmt.eprintfln("Could not start git process: %v", err)
    return false
  }
  if state.exit_code != 0 {
    fmt.eprintln(string(stderr))
    fmt.eprintln("Could not get gitmodules regex")
    return false
  }

  stdout_str := string(stdout)
  for line in strings.split_lines_iterator(&stdout_str) {
    if line == "" { continue }

    _, match, submodule := strings.partition(line, " ")
    if match == "" || submodule == "" { continue }

    check_worktree_cmd := []string{"git", "-C", submodule, "rev-parse", "--is-inside-work-tree"}
    state, stdout, stderr, err = os.process_exec({command = check_worktree_cmd}, context.temp_allocator)
    if err != nil {
      fmt.eprintfln("Could not start git process: %v", err)
      return false
    }
    if state.exit_code == 0 {
      status_cmd := []string{"git", "-C", submodule, "status", "--porcelain"}
      state, stdout, stderr, err = os.process_exec({command = status_cmd}, context.temp_allocator)
      if state.exit_code == 0 && len(stderr) > 0 {
        fmt.printfln("Skipping dirty submodule: %s", submodule)
        continue
      }
    }

    update_cmd := []string{"git", "submodule", "update", "--init", "--", submodule}
    _, stdout, stderr, err = os.process_exec({command = update_cmd}, context.temp_allocator)
    if err != nil {
      fmt.eprintfln("Could not start git process: %v", err)
      return false
    }
    fmt.print(string(stdout))
    fmt.eprint(string(stderr))
  }

  // init-submodules.sh
  when ODIN_OS == .Windows {
    // Give the filesystem a moment after previous git operations
    time.sleep(time.Millisecond * 100)
  }
  common.print_note("Initializing ST-LIB submodules (git submodule update)...", .Info)
  /*
    git submodule update --init --depth=1
  */
  state = common.run_command({"git", "submodule", "update", "--init", "--depth=1"}, cwd = common.STLIB_ROOT)
  if state.exit_code != 0 {
    fmt.eprintfln("Could not init submodules for ST-LIB")
    return false
  }

  when ODIN_OS == .Windows {
    // Give the filesystem a moment after previous git operations
    time.sleep(time.Millisecond * 100)
  }
  stm_root, _ := os.join_path({common.STLIB_ROOT, "STM32CubeH7"}, context.temp_allocator)
  common.print_note("Initializing STM32CubeH7 submodules...", .Info)
  /*
    git submodule update --init --depth=1 Drivers/STM32H7xx_HAL_Driver Drivers/CMSIS/Device/ST/STM32H7xx Drivers/BSP/Components/lan8742
  */
  state = common.run_command({"git", "submodule", "update", "--init", "--depth=1",
    "Drivers/STM32H7xx_HAL_Driver",
    "Drivers/CMSIS/Device/ST/STM32H7xx",
    "Drivers/BSP/Components/lan8742",
  }, cwd = stm_root)
  if state.exit_code != 0 {
    fmt.eprintfln("Could not init submodules for ST-LIB")
    return false
  }

  common.print_note("Init complete", .Ok)
  return true
}

run_init :: proc(init: cmdline.Hyper_InitCommand) -> bool
{
  if !ensure_required_clt() {
    return false
  }
  if !ensure_required_toolchain() {
    return false
  }

  uv_path := ensure_uv()
  if uv_path == "" {
    return false
  }

  setup_python_env_with_uv(uv_path)

  if !init_repo() {
    return false
  }

  if init.dont_clean {
    return true
  }

  clean := cmdline.Hyper_CleanCommand {
    all = true,
  }
  return run_clean(clean)
}
