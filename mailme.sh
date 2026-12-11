#!/usr/bin/env bash

set -o pipefail

if command -v s-nail >/dev/null 2>&1; then
    MAILER="$(command -v s-nail)"
elif command -v mailx >/dev/null 2>&1; then
    MAILER="$(command -v mailx)"
else
    echo >&2 "Required command s-nail or mailx is not installed."
    exit 1
fi

CONF="$HOME/.config/mailme.conf"
if [ ! -e "$CONF" ]; then
    echo "Can not find $CONF, creating with default content" >&2
    mkdir -p "$(dirname "$CONF")" || exit 1
    printf 'ME=%s\n' "$(whoami)" > "$CONF" || exit 1
fi

# shellcheck source=/dev/null
source "$CONF"

if [ -z "${ME+x}" ]; then
    echo "Variable ME must be set in $CONF" >&2
    exit 1
fi

tmp="$(mktemp -d)" || exit 1

cleanup() {
    if [ -d "$tmp" ]; then
        rm -rf "$tmp"
    fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mailme() {
    if tty -s; then
        if [ "$#" -eq 0 ]; then
            printf 'No arguments specified.\nUsage:\n  %s <file|directory>\n  ... | %s <subject>\n' \
                "$(basename "$0")" "$(basename "$0")" >&2
            return 1
        fi

        local subject path resolved_dir dir_name zipped suffix
        local -a attach_args=()

        if [ "$#" -eq 1 ]; then
            subject="$1"
        else
            subject="$# files"
        fi

        for path in "$@"; do
            if [ ! -e "$path" ]; then
                echo "$path: No such file or directory" >&2
                return 1
            elif [ -d "$path" ]; then
                command -v zip >/dev/null 2>&1 || {
                    echo >&2 "Required command zip is not installed."
                    return 1
                }

                resolved_dir="$(cd "$path" && pwd -P)" || {
                    echo "Could not resolve directory: $path" >&2
                    return 1
                }

                dir_name="$(basename "$resolved_dir")"
                [ "$dir_name" = "/" ] && dir_name="root"

                zipped="$tmp/$dir_name.zip"
                suffix=2
                while [ -e "$zipped" ]; do
                    zipped="$tmp/$dir_name-$suffix.zip"
                    suffix=$((suffix + 1))
                done

                echo "compressing $path"
                if ! (cd "$path" && zip -1 -r -q "$zipped" .); then
                    echo "Could not compress $path" >&2
                    return 1
                fi

                attach_args+=(-a "$zipped")
            else
                attach_args+=(-a "$path")
            fi
        done

        echo "sending $subject to $ME"
        if ! date | "$MAILER" -s "$subject" "${attach_args[@]}" "$ME"; then
            echo "Sending failed" >&2
            return 1
        fi
    else
        local subject

        if [ "$#" -gt 0 ]; then
            subject="$*"
        else
            subject="stdin"
        fi

        echo "sending stdin as a body to $ME"
        if ! "$MAILER" -s "$subject" "$ME"; then
            echo "Sending failed" >&2
            return 1
        fi
    fi
}

mailme "$@"
