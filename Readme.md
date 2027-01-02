## HyperloopUPV Hyper utility

This is a utility program to use for HyperloopUPV Firmware subsystem

## Installation

Prebuilt binaries for macos arm64 and linux x64 and arm64 can be found [here](https://github.com/Hyperloop-UPV/Hyper-fw-cli/actions/workflows/build.yml)

## Usage

```
hyper <command> [options]
```
Commmand can be any of ['init', 'help', 'version', 'cli', 'run', 'build', 'flash', 'validator', 'clean', 'examples', 'uart', 'doctor', 'hardfault-analysis', 'stlib-build', 'stlib-sim-tests']

Use `hyper help <command>` to get usage of a specific command

### Building

Install odinlang if you don't have it: https://odin-lang.org/docs/install/

Alternatively, get the latest release with `get-odin-latest.py`

windows: **From this directory**, run
```
odin build . -out:hyper.exe -o:speed
```

linux/macos: **From this directory**, run
```
odin build . -out:hyper -o:speed
```

### Contributing

Since this repo usually doesn't have a lot of activity, making a pull request is not needed unless you want a code review.

If this is your first commit, add yourself / your username to `Contributors.txt`, since you will be included in the 'by' of the CC by licence then.

### License

Hyper-fw-cli is licensed by [HyperloopUPV contributors](https://github.com/Hyperloop-UPV/Hyper-fw-cli/blob/main/Contributors.txt) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0)
