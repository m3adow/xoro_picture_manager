# xoro_picture_manager

A script I wrote years ago for our Xoro CPF 10A1 digital picture frame.
Picks a directory, searches for pictures in it (and all subfolders)
and uploads a random selection of these via ADB.

I added a state file recently and decided I wanted to add it to a Git repo to
see its history. Maybe someone else will have a use for it too.

*It's not nice, it's organically grown, but it works.*

## Development

Run `pre-commit install` once to lint the script with shellcheck on every commit.

`tests/test_reactivate.sh` runs the frame reactivation against a fake `adb` (no frame needed, about
5 seconds), including an adb server that hangs on `kill-server` after the reboot. Every adb call
is bounded by `ADB_TIMEOUT`; when `kill-server` times out, the script kills the adb server process
on `ANDROID_ADB_SERVER_PORT` (default 5037) itself.
