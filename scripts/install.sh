#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

restart=false
if [[ $# -eq 1 && "$1" == "--restart" ]]; then
    restart=true
elif [[ $# -ne 0 ]]; then
    printf 'Usage: %s [--restart]\n' "$0" >&2
    exit 2
fi

running_vitals() {
    /usr/bin/osascript -l JavaScript -e '
        ObjC.import("AppKit");
        const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier("com.faw7an.vitals");
        Number(apps.count);
    '
}

applications="$HOME/Applications"
destination="$applications/Vitals.app"
if [[ -e "$destination" || -L "$destination" ]]; then
    if [[ -L "$destination" ]] ||
       [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null)" != "com.faw7an.vitals" ]]; then
        printf 'Refusing to replace an unrelated item at %s\n' "$destination" >&2
        exit 1
    fi
fi

running="$(running_vitals)"
if [[ "$running" != 0 ]] && ! $restart; then
    printf 'Vitals is running. Quit it first or run %s --restart.\n' "$0" >&2
    exit 1
fi

mkdir -p "$applications"
stage="$(mktemp -d "$applications/.vitals-install.XXXXXX")"

cleanup() {
    if [[ -d "$stage/Previous.app" && ! -e "$destination" ]]; then
        if ! mv "$stage/Previous.app" "$destination"; then
            printf 'Previous install preserved at %s\n' "$stage/Previous.app" >&2
            return
        fi
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

./scripts/bundle.sh "$stage"
codesign --verify --strict "$stage/Vitals.app"
running="$(running_vitals)"
if $restart && [[ "$running" != 0 ]]; then
    /usr/bin/osascript -l JavaScript -e '
        ObjC.import("AppKit");
        const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier("com.faw7an.vitals");
        for (let i = 0; i < Number(apps.count); i++) {
            const app = apps.objectAtIndex(i);
            if (!app.terminate && !app.terminated) throw Error("Vitals did not accept the quit request");
        }
    '
    for ((attempt = 0; attempt < 20; attempt++)); do
        running="$(running_vitals)"
        if [[ "$running" == 0 ]]; then break; fi
        sleep 0.5
    done
    if [[ "$running" != 0 ]]; then
        printf 'Vitals is still running. Installation stopped before replacing the app.\n' >&2
        exit 1
    fi
fi
if [[ "$(running_vitals)" != 0 ]]; then
    printf 'Vitals launched during installation. Quit it and try again.\n' >&2
    exit 1
fi
if [[ -d "$destination" ]]; then
    mv "$destination" "$stage/Previous.app"
fi
mv "$stage/Vitals.app" "$destination"
if $restart; then
    open -g "$destination"
fi
printf 'Installed %s\nPin it to the Dock from there.\n' "$destination"
