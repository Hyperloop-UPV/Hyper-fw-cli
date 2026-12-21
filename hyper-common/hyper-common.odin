#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_common

import "core:os"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:text/regex"
import "core:terminal/ansi"

Hyper_Status :: enum {
  Ok,
  Wrong,
  Warn,
  Missing,
  Info,
}

/* strip ansi escape sequences */
strip_ansi :: proc(text: string, allocator := context.temp_allocator) -> string
{
  // return re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", text)
  if len(text) == 0 {
    return text
  }

  builder := strings.builder_make(context.temp_allocator)

  for i := 0; i < len(text); {
    if text[i] == 0x1B {
      if i + 1 < len(text) && text[i + 1] == '[' {
        i += 2

        for i < len(text) {
          c := text[i]
          if (c >= '0' && c <= '9') || c == ';' {
            i += 1
          } else {
            break
          }
        }

        if i < len(text) {
          c := text[i]
          if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') {
            i += 1
          }
        }
        continue
      }      
    }

    // Not an ANSI escape sequence, copy
    strings.write_byte(&builder, text[i])
    i += 1
  }

  return strings.clone(strings.to_string(builder), allocator)
}

status_tag :: proc(status: Hyper_Status) -> string
{
  if COLOR_ENABLED {
    switch status {
      case .Ok: return ansi.CSI + ansi.FG_GREEN + ";" + ansi.SGR + "[ok]" + ansi.CSI + ansi.RESET + ansi.SGR
      case .Wrong: return ansi.CSI + ansi.FG_RED + ";" + ansi.SGR + "[wrong]" + ansi.CSI + ansi.RESET + ansi.SGR
      case .Warn: return ansi.CSI + ansi.FG_YELLOW + ";" + ansi.SGR + "[warn]" + ansi.CSI + ansi.RESET + ansi.SGR
      case .Missing: return ansi.CSI + ansi.FG_YELLOW + ";" + ansi.SGR + "[missing]" + ansi.CSI + ansi.RESET + ansi.SGR
      case .Info: return ansi.CSI + ansi.FG_CYAN + ";" + ansi.SGR + "[info]" + ansi.CSI + ansi.RESET + ansi.SGR
    }
  } else {
    switch status {
      case .Ok: return "[ok]"
      case .Wrong: return "[wrong]"
      case .Warn: return "[warn]"
      case .Missing: return "[missing]"
      case .Info: return "[info]"
    }
  }
  return ""
}

print_note :: proc(message: string, status: Hyper_Status = .Info)
{
  fmt.printfln("  %s %s", status_tag(status), message)
}

print_command_context :: proc(cmd: []string, cwd: string)
{
  @static prev_dir: string = ""

  if !COLOR_ENABLED {
    fmt.printf("== Running ==\n" +
                 "$")
  } else {
    fmt.printf(ansi.CSI + ansi.FG_BLUE + ";" + ansi.BOLD + ansi.SGR + 
                 "== Running ==\n" + "$" + ansi.CSI + ansi.RESET + ansi.SGR)
  }

  if cwd != prev_dir {
    fmt.printfln(" %s %v", cwd, cmd)
    prev_dir = cwd
  } else {
    fmt.printfln(" %v", cmd)
  }
}

print_detail :: proc(label, value: string, flush := true)
{
  if !COLOR_ENABLED {
    fmt.printfln("  %s: %s", label, value, flush = flush)
  } else {
    fmt.printfln("  " + ansi.CSI + ansi.FAINT + ansi.SGR + "%s:" + ansi.CSI + ansi.RESET + ansi.SGR + " %s",
      label, value, flush = flush)
  }
}

print_action :: proc(title: string, details: [][2]string)
{
  buf: [64]u8
  dashcount := min(len(title), len(buf))
  mem.set(&buf[0], '-', dashcount)
  if !COLOR_ENABLED {
    fmt.printfln("\n%s\n%.*s", title, dashcount, &buf[0])
  } else {
    fmt.printfln("\n" + ansi.CSI + ansi.FG_MAGENTA + ";" + ansi.BOLD + ansi.SGR + "%s" + ansi.CSI + ansi.RESET + ansi.SGR, title)
    fmt.printfln(ansi.CSI + ansi.FAINT + ansi.SGR + "%s" + ansi.CSI + ansi.RESET + ansi.SGR, buf[:dashcount])
  }

  for lab_val in details {
    label, _ := strings.replace(lab_val[0], "-", " ", -1, context.temp_allocator)
    value := lab_val[1]
    print_detail(label, value)
  }
}

/////////////////////////////////

ensure_file :: proc(path, label: string) -> bool
{
  if !os.is_file(path) {
    fmt.eprintfln("%s not found in path: %s", label, path)
    return false
  }
  return true
}

download_file :: proc(url, destination: string) -> bool
{
  status: os.Process_State
  when ODIN_OS == .Windows {
    status = run_command({
      "powershell", "-NoProfile", "-Command",
      fmt.tprintf("Invoke-WebRequest -Uri %s -OutFile %s", url, destination),
    })
  } else {
    switch AVAILABLE_DOWNLOADER {
      case .curl: {
        status = run_command({"curl", "-LsSf", url, "-o", destination})
      }

      case .wget: {
        status = run_command({"wget", "-q", "-O", destination, url})
      }

      case .none: fallthrough
      case: {
        fmt.eprintln("No available downloaders, please install curl or wget")
        return false
      }
    }
  }
  if status.exit_code != 0 {
    fmt.eprintfln("Failed to download %s. Exit code: %d", url, status.exit_code)
  }
  return status.exit_code == 0
}

// TODO: use core:archive to extract?

extract_all_from_zip :: proc(filename, dest: string) -> bool
{
  status: os.Process_State
  when ODIN_OS == .Windows {
    status = run_command({"powershell", "Expand-Archive", "-LiteralPath", filename, "-DestinationPath", dest})
  } else {
    if .tar in AVAILABLE_UNZIPPER {
      status = run_command({"tar", "-xvf", filename, "-C", dest})
    } else if .unzip in AVAILABLE_UNZIPPER {
      status = run_command({"unzip", filename, "-d", dest})
    } else {
      fmt.eprintln("No available unzip programs, please install unzip or tar")
      return false
    }
  }
  if status.exit_code != 0 {
    fmt.eprintfln("Failed to extract from zip %s. Exit code: %d", filename, status.exit_code)
  }
  return status.exit_code == 0
}

extract_all_from_tar :: proc(filename, dest: string) -> bool
{
  status: os.Process_State
  if .tar in AVAILABLE_UNZIPPER {
    status = run_command({"tar", "-xvf", filename, "-C", dest})
  } else {
    fmt.eprintln("No available .tar.gz/.tgz extraction programs, please install tar")
    return false
  }
  if status.exit_code != 0 {
    fmt.eprintfln("Failed to extract from tgz %s. Exit code: %d", filename, status.exit_code)
  }
  return status.exit_code == 0
}

getenv :: proc(var: ^string, name: string, default: string = "", allocator := context.allocator) {
  var^ = os.get_env(name, allocator)
  if var^ == "" {
    var^ = default
  }
}

command_path :: proc(name: string, allocator := context.allocator) -> string
{
  if os.is_file(name) {
    info, err := os.stat(name, context.temp_allocator)
    if err == nil && os.Permission_Flag.Execute_User in info.mode {
      return name
    }
  }

  path_env := os.get_env("PATH", context.temp_allocator)
  if path_env == "" {
    return ""
  }

  sep: [1]u8 = {os.Path_List_Separator}
  path_split_char := string(sep[:])
  home_dir, _ := os.user_home_dir(context.temp_allocator)
  for dir in strings.split_iterator(&path_env, path_split_char) {
    if dir == "" {
      continue
    }

    // Expand a leading ~/ so PATH entries like "~/hyperloop/Odin/" keep working
    dir_expanded := dir
    if len(dir) > 0 && dir[0] == '~' {
      if dir == "~" {
        dir_expanded = home_dir
      } else if strings.has_prefix(dir, "~/") {
        dir_expanded, _ = os.join_path({home_dir, dir[2:]}, context.temp_allocator)
      }
    }

    path, _ := os.join_path({dir_expanded, name}, context.temp_allocator)
    when ODIN_OS == .Windows {
      extensions := []string{"", "exe", "bat", "cmd", "com"}
      for ext in extensions {
        full_path_ext, _ := os.join_filename(path, ext, context.temp_allocator)
        if os.is_file(full_path_ext) {
          return strings.clone(full_path_ext, allocator)
        }
      }
    } else {
      if os.is_file(path) {
        info, err := os.stat(path, context.temp_allocator)
        if err == nil && os.Permission_Flag.Execute_User in info.mode {
          return strings.clone(path, allocator)
        }
      }
    }
  }

  return strings.clone("", allocator)
}

exec_command :: proc(cmd: []string, cwd: string = REPO_ROOT, env: []string = nil, wait: bool = true) -> (os.Process, os.Process_State)
{
  print_command_context(cmd, cwd)
  os.flush(os.stdout)
  environment := env
  if len(env) != 0 {
    new_env := make([dynamic]string, context.temp_allocator)
    cur_env, _ := os.environ(context.temp_allocator)
    append(&new_env, ..cur_env[:])
    append(&new_env, ..env[:])
    environment = new_env[:]
  }

  desc := os.Process_Desc {
    command = cmd,
    working_dir = cwd,
    env = environment,
    stdin = os.stdin,
    stdout = os.stdout,
    stderr = os.stderr,
  }
  process, err := os.process_start(desc)
  if err != nil {
    fmt.eprintfln("Could not start process %v: %v", cmd, err)
    return os.Process{}, os.Process_State{}
  }

  state: os.Process_State
  if wait {
    state, err = os.process_wait(process)
    if err != nil {
      fmt.eprintfln("Could not wait for process %v: %v", cmd, err)
    }
    return os.Process{}, state
  } else {
    return process, os.Process_State{}
  }
}

run_command :: #force_inline proc(cmd: []string, cwd: string = REPO_ROOT, env: []string = nil) -> os.Process_State
{
  _, state := exec_command(cmd, cwd, env, wait = true)
  return state
}

read_command_first_line :: proc(cmd: []string, preferred_pattern: string = "", allocator := context.allocator) -> string
{
  desc := os.Process_Desc { command = cmd }
  _, stdout, stderr, err := os.process_exec(desc, context.temp_allocator)
  if err != nil {
    fmt.eprintfln("Could not run process %v: %v", cmd, err)
    return strings.clone("", allocator)
  }

  cleaned_lines := make([dynamic]string, context.temp_allocator)
  streams := [2][]u8{stdout, stderr}
  for stream in streams {
    str := string(stream)
    for line in strings.split_lines_iterator(&str) {
      stripped := strings.trim_space(strip_ansi(line))
      if len(stripped) != 0 {
        append(&cleaned_lines, stripped)
      }
    }
  }

  if preferred_pattern != "" {
    reg, reg_err := regex.create(preferred_pattern, {.Case_Insensitive})
    if reg_err != nil {
      fmt.eprintfln("Could not create regexpr '%s': %v", preferred_pattern, reg_err)
      return strings.clone("", allocator)
    }
    defer regex.destroy(reg)

    for line in cleaned_lines {
      capture, ok := regex.match(reg, line)
      defer regex.destroy_capture(capture)
      if ok {
        return line
      }
    }
  }

  if len(cleaned_lines) != 0 {
    return strings.clone(cleaned_lines[0], allocator)
  }
  return strings.clone("", allocator)
}

//////////////////////////

collect_examples :: proc() -> (macros: [dynamic]string, file_map: map[string]string) {
  examples_dir, _ := os.join_path({REPO_ROOT, "Core", "Src", "Examples"}, context.temp_allocator)
  pattern, _ := os.join_path({examples_dir, "*.cpp"}, context.temp_allocator)
  files, err := os.glob(pattern, context.temp_allocator)
  if err != nil {
    return
  }

  macro_pattern := `EXAMPLE_[A-Z0-9_]+`
  file_map = make(map[string]string, context.allocator)

  for file in files {
    data, read_err := os.read_entire_file(file, context.temp_allocator)
    if read_err != nil {
      continue
    }
    text := string(data)

    it, iter_err := regex.create_iterator(text, macro_pattern, {})
    if iter_err != nil {
      fmt.eprintfln("Could not create iterator for %s: %v", file, iter_err)
      continue
    }
    defer regex.destroy_iterator(it)

    for {
      cap, _, ok := regex.match_iterator(&it)
      if !ok {
        break
      }
      macro := cap.groups[0]
      if _, exists := file_map[macro]; !exists {
        file_map[macro] = file
        append(&macros, macro)
      }
      regex.destroy_capture(cap)
    }
  }
  return
}

find_example_file :: proc(example_macro: string) -> (file_path: string, ok: bool) {
  macros, file_map := collect_examples()
  defer delete(macros)
  defer delete(file_map)
  path, exists := file_map[example_macro]
  return path, exists
}
