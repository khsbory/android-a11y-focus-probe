# TalkBack speech logger

Records the phrases that TalkBack on a USB-connected Android phone asks the speech engine to speak, and saves them on this computer as one plain-text file per day. It reads the phone's `adb logcat` output. A logged phrase is evidence that TalkBack requested speech; it does not prove that audio was actually played or heard.

The logger uses only the Python standard library (no `pip install`). It runs on Windows with the PowerShell helper scripts; `talkback_logger.py` itself is portable.

## Privacy warning

- Every app's spoken text is recorded, so logs can contain names, amounts, messages and other personal data. Treat the `logs` folder as sensitive and never publish or share it.
- On the **first start** the logger also saves whatever speech is still in the phone's log buffer (previous activity), and it does not clear that buffer. Deleting `logs/logger-state.json` makes the buffer be saved again.
- Nothing is sent anywhere: no upload, no cloud sync, no telemetry. Files stay in the `logs` folder next to the script. Backup or sync software you installed yourself may still copy that folder, so keep it out of synced locations.
- Nothing is deleted automatically. Stop the logger and delete old daily files yourself when you no longer need them.
- Do not record screens that show passwords, payment details or other credentials. Only record devices and accounts you are authorized to test.

## Requirements

- Python 3.9 or later.
- Android Platform Tools (`adb`) and a phone with USB debugging enabled and this computer authorized.
- On the phone, set TalkBack's log output level to **VERBOSE** (TalkBack settings, Developer settings). Keep node-tree debugging off. The scripts never change phone settings or turn TalkBack on or off. If TalkBack is off, no new speech is logged even though the phone shows as connected.
- For the helper scripts: PowerShell 7 (`pwsh`) or Windows PowerShell 5.1.

## Configuration

Set these in the same shell before starting the logger:

```powershell
$env:ADB_PATH = 'C:\path\to\platform-tools\adb.exe'   # optional; default: adb on PATH
$env:ANDROID_SERIAL = 'your-device-serial'              # required when several devices are attached
```

- `ADB_PATH`: adb executable. `TALKBACK_ADB` is accepted as a fallback.
- `ANDROID_SERIAL`: the one device to follow. If it is unset and exactly one device is in `device` state, that device is used. If several are attached and it is unset, nothing is recorded and a warning is written to the run log, so the wrong phone is never recorded by accident. Once a device has been picked, the logger sticks to it across reconnects. `unauthorized` and `offline` devices are ignored. `TALKBACK_SERIAL` is accepted as a fallback.
- Retry (5 s), device watchdog (10 s) and adb timeout (10 s) are constants at the top of `talkback_logger.py`.

## Usage

Run from the repository root; no administrator rights are needed. `-ExecutionPolicy Bypass` applies to that one process only.

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\talkback-logger\start_logger.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\talkback-logger\status_logger.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\talkback-logger\stop_logger.ps1
```

Use `powershell.exe` instead of `pwsh` if PowerShell 7 is not installed.

- `start_logger.ps1` starts the logger in a hidden window. Starting twice is safe: it reports the running instance. It refuses the Microsoft Store `python.exe` alias and Python older than 3.9, and it verifies the process it started before saving the PID.
- `status_logger.ps1` prints whether the logger runs, whether a phone is connected, today's file size and the last record time. It never prints recorded text.
- `stop_logger.ps1` stops only the logger that this folder's PID file points to (after checking its command line) and the `adb` child it started. Other Python or adb processes, including the adb server, are left alone.
- `start-hidden.vbs` starts the logger with no console window at all (for example from Task Scheduler or a shortcut). It runs `start_logger.ps1` from its own folder using `pwsh` when installed, otherwise `powershell.exe`.

All scripts locate the logger relative to their own folder, so the folder can be moved. Console programs started from some terminals can flash a window; use `start-hidden.vbs` when that matters (for example with a screen reader).

You can also run the logger in the foreground: `python -X utf8 tools/talkback-logger/talkback_logger.py --console` (stop with Ctrl+C).

## Files

| Path | Content |
| --- | --- |
| `logs/YYYY-MM-DD.txt` | One line per phrase: `HH:MM:SS spoken text`. UTF-8, no BOM, LF line endings. The date is taken from the phone's log time and is not converted; a new file starts after midnight. Multi-line phrases are joined with spaces. A phrase whose continuation never arrived ends with `[partial]`. |
| `logs/logger-state.json` | Restart de-duplication state. Do not delete it. It contains recent spoken text, so treat it as sensitive. |
| `logs/logger-run.log` | Operational log without spoken text (1 MiB rotation, one backup). |
| `logs/logger.pid` | PID of the running logger. |

Files are flushed after every line, so another program can read them while the logger runs, as long as it opens them with shared access. Editors that take an exclusive lock can block writing; the logger then logs a generic error and retries.

## Compatibility

Tested on December 8, 2026, on a Galaxy S23 (SM-S911N) running Android 16:

- **Google TalkBack 17.2.0.1032531236:** Supported on this device. With VERBOSE logging enabled and TalkBack restarted, the logger saved 12 lines that covered all 10 focus moves, with no duplicates or partial lines. Multi-line utterances were not observed in this device test.
- **Samsung TalkBack 16.2.00.12:** Not supported on this device. It did not expose spoken text in logcat after enabling VERBOSE logging and restarting TalkBack. You can install and use Google TalkBack on the same Samsung phone to record speech.

## How it works

- The logger streams `adb -s SERIAL logcat -v time -v year` without an ADB tag filter. In live mode, Python ignores lines whose log tag does not start with `talkback`. This includes tags such as `talkback: SpeechControllerImpl`, for which the colon and space are part of the tag. The full stream is not saved. Replay continues to accept any tag in the supplied file.
- The `year` option makes the phone print a four-digit year. Lines without a year are still parsed: the current year is assumed, and a date more than two days past noon today is treated as last year. Leap days and impossible dates are handled.
- Phrases are matched from `Speaking fragment text="...", utteranceId=...`. The logger also passes continuation lines with a TalkBack tag to the parser, which can rejoin fragments that share the same tag and process prefix.
- Duplicates are suppressed after a restart (by timestamp and key) and within one run (same second, same utterance id, same text). Older timestamps than the last record are discarded, so setting the phone clock backwards can hide new records until it catches up.
- If the phone disconnects, the logger waits and resumes automatically when it returns. Errors are retried after 5 seconds.
- Appending to the text file and replacing the state file are two separate steps. A power cut between them can duplicate the last line after a restart.

## Replay (no phone)

Replay parses a saved logcat file and needs no adb. Use synthetic input only, and an output folder other than the real `logs` folder (replay refuses it). `--today` is replay-only; `--state` chooses a state file path.

```sh
python -X utf8 tools/talkback-logger/talkback_logger.py --replay tools/tests/log_sample.txt --out tools/tests/out/logger --today 2026-10-22
```

## Tests

All tests use synthetic data and fake adb programs; no phone is needed.

```sh
cd tools/talkback-logger
python -X utf8 -m unittest discover -s tests -v
```

The PowerShell tests need Windows (they compile small fake `adb.exe` programs with the .NET Framework compiler) and should be run one at a time, with each engine:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\test_scripts.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\test_start_failures.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\test_integration.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_scripts.ps1
```

Run `python` from a plain Python install. Some virtual-environment launchers start an extra parent process, which the process-tree checks in these tests do not expect. The PowerShell tests create fixture folders under the system temp folder (or `TALKBACK_TEST_DIR` if set) and leave them in place; delete them when finished. The Python tests remove their own temp folder.

## Limits

- Depends on TalkBack's log format and log level. If a TalkBack or Android update changes the log lines, the parser may need an update.
- Whether every device uses the same tag and process prefix for all lines of a long phrase is not guaranteed; incomplete phrases are saved with `[partial]` when flushed.
- The phone buffer is finite. Speech that scrolled out of it while the logger was off cannot be recovered.
- The phone and this computer are assumed to be in the same time zone.
- If the logger process is force-killed, a phrase still being assembled in memory can be lost.

## License

See the repository [LICENSE](../../LICENSE) and [NOTICE](../../NOTICE).
