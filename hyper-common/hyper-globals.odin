#+vet style
#+vet unused
#+vet unused-variables
#+vet unused-imports
#+vet shadowing
package hyper_common

import "core:os"
import "core:fmt"
import "core:mem"
import "core:reflect"
import "core:strconv"
import "core:strings"
import "core:terminal"
import "core:unicode/utf8"

import cmdline "../hyper-cmdline"

REPO_ROOT: string
TOOLS_DIR: string
STLIB_ROOT: string
BUILD_EXAMPLE_SCRIPT: string
PREFLASH_CHECK_SCRIPT: string
INIT_SCRIPT: string
STLIB_BUILD_SCRIPT: string
STLIB_SIM_TESTS_SCRIPT: string
HARD_FAULT_ANALYSIS_SCRIPT: string
LATEST_ELF: string

DEFAULT_PRESET: string
DEFAULT_FLASH_METHOD: cmdline.Hyper_FlashMethod
DEFAULT_UART_TOOL: cmdline.Hyper_UartTool
DEFAULT_UART_PORT: string
DEFAULT_UART_BAUD: int
DEFAULT_REQUIRED_CLT_VERSION: string
DEFAULT_CLT_ROOT: string
DEFAULT_CLT_INSTALLER: string
DEFAULT_CLT_DOWNLOAD_URL: string
DEFAULT_UV_VERSION: string

COLOR_ENABLED: bool

CLT_PRODUCT_PAGE :: "https://www.st.com/en/development-tools/stm32cubeclt.html"
CLT_RELEASE_NOTE :: "https://www.st.com/resource/en/release_note/rn0132-stm32cube-commandline-toolset-release-v1210-stmicroelectronics.pdf"
UV_INSTALL_PAGE :: "https://docs.astral.sh/uv/getting-started/installation/"

HELP_BANNER_BLOCKS := []string {"",
`
██╗  ██╗██╗   ██╗██████╗ ███████╗██████╗ ██╗      ██████╗  ██████╗ ██████╗
██║  ██║╚██╗ ██╔╝██╔══██╗██╔════╝██╔══██╗██║     ██╔═══██╗██╔═══██╗██╔══██╗
███████║ ╚████╔╝ ██████╔╝█████╗  ██████╔╝██║     ██║   ██║██║   ██║██████╔╝
██╔══██║  ╚██╔╝  ██╔═══╝ ██╔══╝  ██╔══██╗██║     ██║   ██║██║   ██║██╔═══╝
██║  ██║   ██║   ██║     ███████╗██║  ██║███████╗╚██████╔╝╚██████╔╝██║
╚═╝  ╚═╝   ╚═╝   ╚═╝     ╚══════╝╚═╝  ╚═╝╚══════╝ ╚═════╝  ╚═════╝ ╚═╝
`,
  "",
`
                                   ▅█╖
██╗   ██╗██████╗ ██╗   ██╗         ██║
██║   ██║██╔══██╗██║   ██║     ▅█╗ ██║
██║   ██║██████╔╝██║   ██║     ██████║   ▅▅▅╖
██║   ██║██╔═══╝ ╚██╗ ██╔╝     ▀█╔═██║ ▅██▀╔╝
╚██████╔╝██║      ╚████╔╝       ╘╝ █▀▅██▀╔╝
 ╚═════╝ ╚═╝       ╚═══╝           ▅██▀╔╝
                                   █▀╔╝
                                   ╘╝
`,
  "",
  "Hyper © 2026 by HyperloopUPV Firmware subsystem under CC By 4.0",
  "",
  "Build • Flash • UART • Diagnostics • Clean • ST-LIB",
}
HELP_BANNER_BUILDER: strings.Builder
HELP_BANNER: string
HELP_BANNER_WIDTH :: 82
SERIAL_PATTERNS : []string : {
  "/dev/serial/by-id/*",
  "/dev/cu.usbmodem*",
  "/dev/cu.usbserial*",
  "/dev/cu.wchusbserial*",
  "/dev/ttyACM*",
  "/dev/ttyUSB*",
  "/dev/tty.usbmodem*",
  "/dev/tty.usbserial*",
  "/dev/tty.wchusbserial*",
}

AVAILABLE_DOWNLOADER: enum {
  none = 0,
  curl,
  wget,
}

AVAILABLE_UNZIPPER: bit_set[enum {
  none = 0,
  unzip,
  tar,
}]

setup_globals :: proc()
{
  setup_path :: proc(var: ^string, paths: []string) {
    os_err: os.Error
    
    var^, os_err = os.join_path(paths, context.allocator)
    fmt.assertf(os_err == nil, "Could not join %v path: %v", paths, os_err)
  }

  ok: bool
  os_err: os.Error
  REPO_ROOT, os_err = os.get_working_directory(context.allocator)
  fmt.assertf(os_err == nil, "Could not get executable directory: %v", os_err)

  setup_path(&TOOLS_DIR, {REPO_ROOT, "tools"})
  {
    // When running directly inside ST-LIB there is no deps/ST-LIB submodule,
    // so treat the repo root itself as the ST-LIB root.
    candidate, _ := os.join_path({REPO_ROOT, "deps", "ST-LIB"}, context.temp_allocator)
    root_build, _ := os.join_path({REPO_ROOT, "tools", "build.py"}, context.temp_allocator)

    if STLIB_ROOT != "" { delete(STLIB_ROOT) }

    if !os.is_dir(candidate) && os.is_file(root_build) {
      STLIB_ROOT = strings.clone(REPO_ROOT, context.allocator)
    } else {
      STLIB_ROOT = strings.clone(candidate, context.allocator)
    }
  }
  setup_path(&BUILD_EXAMPLE_SCRIPT, {TOOLS_DIR, "build-example.sh"})
  setup_path(&PREFLASH_CHECK_SCRIPT, {TOOLS_DIR, "preflash_check.py"})
  setup_path(&INIT_SCRIPT, {TOOLS_DIR, "init.sh"})
  setup_path(&STLIB_BUILD_SCRIPT, {STLIB_ROOT, "tools", "build.py"})
  setup_path(&STLIB_SIM_TESTS_SCRIPT, {STLIB_ROOT, "tools", "run_sim_tests.sh"})
  setup_path(&HARD_FAULT_ANALYSIS_SCRIPT, {TOOLS_DIR, "hard_fault_analysis.py"})
  setup_path(&LATEST_ELF, {REPO_ROOT, "out", "build", "latest.elf"})

  getenv(&DEFAULT_PRESET, "HYPER_DEFAULT_PRESET", "nucleo-debug")
  flash_method_str: string
  getenv(&flash_method_str, "HYPER_FLASH_METHOD", "auto")
  DEFAULT_FLASH_METHOD, ok = reflect.enum_from_name(cmdline.Hyper_FlashMethod, flash_method_str)
  if !ok {
    fmt.eprintfln("Invalid Flash method for HYPER_FLASH_METHOD env.\n" + 
                  "Possible values are: %v", reflect.enum_field_names(cmdline.Hyper_FlashMethod))
    os.exit(2)
  }

  uart_tool_str: string
  getenv(&uart_tool_str, "HYPER_UART_TOOL", "auto")
  DEFAULT_UART_TOOL, ok = reflect.enum_from_name(cmdline.Hyper_UartTool, uart_tool_str)
  if !ok {
    fmt.eprintfln("Invalid Uart tool for HYPER_UART_TOOL env.\n" +
                  "Possible values are: %v", reflect.enum_field_names(cmdline.Hyper_UartTool))
    os.exit(2)
  }

  getenv(&DEFAULT_UART_PORT, "HYPER_UART_PORT")

  {
    baud: string
    getenv(&baud, "HYPER_UART_BAUD", "115200")
    DEFAULT_UART_BAUD, ok = strconv.parse_int(baud)
    fmt.assertf(ok, "Invalid HYPER_UART_BAUD, expected an integer")
  }

  getenv(&DEFAULT_REQUIRED_CLT_VERSION, "HYPER_REQUIRED_STM32_CLT_VERSION", "1.21.0")
  getenv(&DEFAULT_CLT_ROOT, "HYPER_STM32CLT_ROOT")
  if DEFAULT_CLT_ROOT == "" {
    getenv(&DEFAULT_CLT_ROOT, "STM32_CLT_ROOT")
  }
  getenv(&DEFAULT_CLT_INSTALLER, "HYPER_STM32CLT_INSTALLER")
  getenv(&DEFAULT_CLT_DOWNLOAD_URL, "HYPER_STM32CLT_DOWNLOAD_URL")
  getenv(&DEFAULT_UV_VERSION, "HYPER_UV_VERSION")
  COLOR_ENABLED = terminal.color_depth != .None

  strings.write_string(&HELP_BANNER_BUILDER, "╔")
  for i := 0; i < HELP_BANNER_WIDTH; i += 1 {
    strings.write_string(&HELP_BANNER_BUILDER, "═")
  }
  strings.write_string(&HELP_BANNER_BUILDER, "╗\n")

  buf: [HELP_BANNER_WIDTH]u8
  mem.set(&buf[0], ' ', HELP_BANNER_WIDTH)

  for block in HELP_BANNER_BLOCKS {
    max_width := 0
    trimmed := strings.trim(block, "\n\r")
    lines := strings.split_lines(trimmed, context.temp_allocator) or_continue
    for line in lines {
      _, _, w := utf8.grapheme_count(line)
      if w > max_width { max_width = w }
    }

    rem := HELP_BANNER_WIDTH - max_width
    left := rem / 2
    base_right := left
    if left + base_right + max_width < HELP_BANNER_WIDTH {
      base_right += 1
    }

    for line in lines {
      _, _, w := utf8.grapheme_count(line)
      right := base_right + (max_width - w)
      strings.write_string(&HELP_BANNER_BUILDER, "║")
      strings.write_bytes(&HELP_BANNER_BUILDER, buf[:left])
      strings.write_string(&HELP_BANNER_BUILDER, line)
      strings.write_bytes(&HELP_BANNER_BUILDER, buf[:right])
      strings.write_string(&HELP_BANNER_BUILDER, "║\n")
    }
  }
  strings.write_string(&HELP_BANNER_BUILDER, "╚")
  for i := 0; i < HELP_BANNER_WIDTH; i += 1 {
    strings.write_string(&HELP_BANNER_BUILDER, "═")
  }
  strings.write_string(&HELP_BANNER_BUILDER, "╝")

  HELP_BANNER = strings.to_string(HELP_BANNER_BUILDER)

  if command_path("curl", context.temp_allocator) != "" {
    AVAILABLE_DOWNLOADER = .curl
  } else if command_path("wget", context.temp_allocator) != "" {
    AVAILABLE_DOWNLOADER = .wget
  } else {
    AVAILABLE_DOWNLOADER = .none
    print_note("No available downloader, you might need to install curl or wget for some commands", .Warn)
  }

  if command_path("unzip", context.temp_allocator) != "" {
    AVAILABLE_UNZIPPER |= { .unzip }
  }
  if command_path("tar", context.temp_allocator) != "" {
    AVAILABLE_UNZIPPER |= { .tar }
  }
  
  if .unzip not_in AVAILABLE_UNZIPPER && .tar not_in AVAILABLE_UNZIPPER {
    AVAILABLE_UNZIPPER = { .none }
    print_note("No available program to unzip files, you might need to install unzip or tar", .Warn)
  }
}

free_all_globals :: proc()
{
  delete(TOOLS_DIR)
  delete(STLIB_ROOT)
  delete(BUILD_EXAMPLE_SCRIPT)
  delete(PREFLASH_CHECK_SCRIPT)
  delete(INIT_SCRIPT)
  delete(STLIB_BUILD_SCRIPT)
  delete(STLIB_SIM_TESTS_SCRIPT)
  delete(HARD_FAULT_ANALYSIS_SCRIPT)
  delete(LATEST_ELF)
  delete(REPO_ROOT)
  strings.builder_destroy(&HELP_BANNER_BUILDER)
}
