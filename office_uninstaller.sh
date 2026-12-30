#!/bin/sh

# Author : jim ye
# Interactive uninstaller for Microsoft Office for Mac 2021/2024/365
# (tested on these; paths of 2011/2016/2019 are included but not tested)
#
# Usage:  sh -c "$(curl -fsSL https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_uninstaller.sh)"
#         (asks for the macOS password itself; "sudo sh -c ..." works too)
# Without options: scenario menu. See also --scan, --reset, --keep-mail,
# --clean, --uninstall (selective), --reset-licenses,
# --restore-licenses DIR and --reset-auth.
#
# Reference:
# 1.https://support.microsoft.com/en-us/kb/2398768
# 2.https://support.microsoft.com/en-us/office/troubleshoot-office-for-mac-issues-by-completely-uninstalling-before-you-reinstall-ec3aa66e-6a76-451f-9d35-cba2e14e94c0?omkt=en-us&ui=en-us&rs=en-us&ad=us

SCRIPT_VERSION="2026-12-30 LTSC menu.1"
SCRIPT_URL="https://raw.githubusercontent.com/f0nwa/OfficeUninstall/master/office_uninstaller.sh"
REMOVED=0
CLEAN_PROFILE=0

# ---------------------------------------------------------------- colors
ESC="$(printf '\033')"
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    CYAN="${ESC}[36m"; BOLD="${ESC}[1m"; GREEN="${ESC}[32m"; YELLOW="${ESC}[33m"
    RED="${ESC}[31m"; DETAIL=""; MAGENTA="${ESC}[35m"; RESET="${ESC}[0m"
else
    CYAN=""; BOLD=""; GREEN=""; YELLOW=""; RED=""; DETAIL=""; MAGENTA=""; RESET=""
fi

# ---------------------------------------------------------------- language
# Messages are shown in Russian when the macOS language is Russian, else in English.
LANG_UI=en
detect_lang()   # detect_lang [user_home]
{
    first=""
    # Read the user's global preferences directly: under sudo "defaults -g" would read root's.
    if [ -n "$1" ]; then
        first="$(defaults read "$1/Library/Preferences/.GlobalPreferences" AppleLanguages 2>/dev/null | sed -n '2p')"
    fi
    [ -n "$first" ] || first="$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p')"
    [ -n "$first" ] || first="${LC_ALL:-${LANG:-}}"
    case "$first" in
        *ru*|*RU*) LANG_UI=ru ;;
        *) LANG_UI=en ;;
    esac
}
tx() { if [ "$LANG_UI" = "ru" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
detect_lang

# ---------------------------------------------------------------- output helpers
title() { printf '\n%s%s%s%s\n' "$BOLD" "$CYAN" "$1" "$RESET"; }
info()  { printf '  %s%s%s\n' "$DETAIL" "$1" "$RESET"; }
warn()  { printf '  %s! %s%s\n' "$YELLOW" "$1" "$RESET"; }
fail()  { printf '  %s✗ %s%s\n' "$RED" "$1" "$RESET"; }
ok()    { printf '  %s✓%s %s%s%s\n' "$GREEN" "$RESET" "$DETAIL" "$1" "$RESET"; }

MODE=run          # "scan": only count what exists, print and delete nothing
FOUND_SYSTEM=0
FOUND_PROFILE=0
FOUND_PERSONAL=0
FOUND_DEFENDER=0
FOUND_ONEDRIVE=0
DO_ONEDRIVE=0
AUTOMATIC=0
KEEP_MAIL=0
KC_COUNT=0
KC_RC=0
AUTH_FAILED=0
DO_SYSTEM=0
DO_DEFENDER=0
FAILED=""
PROTECT_PERSONAL=0
STEP_TITLE=""
step_end() { STEP_TITLE=""; }
# The title is printed lazily, only when something is actually removed in the step.
step() { [ "$MODE" = "scan" ] && return; STEP_TITLE="$1"; }

# ---------------------------------------------------------------- spinner
SPIN_PID=""
spin_start()
{
    [ -t 1 ] || return 0
    spin_stop
    msg="$1"
    cols="$(tput cols 2>/dev/null || echo 80)"
    max=$((cols - 8))
    [ "$max" -lt 20 ] && max=20
    if [ "${#msg}" -gt "$max" ]; then
        msg="$(printf '%s' "$msg" | cut -c1-$((max - 3)))..."
    fi
    (
        while :; do
            for f in ⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏; do
                printf '\r%s[2K  %s%s%s %s%s%s' "$ESC" "$CYAN" "$f" "$RESET" "$DETAIL" "$msg" "$RESET"
                sleep 0.1
            done
        done
    ) &
    SPIN_PID=$!
}
spin_stop()
{
    if [ -n "$SPIN_PID" ]; then
        kill -KILL "$SPIN_PID" 2>/dev/null
        wait "$SPIN_PID" 2>/dev/null
        SPIN_PID=""
        printf '\r%s[2K' "$ESC"
    fi
}
install_traps()
{
    trap 'spin_stop' EXIT
    trap 'spin_stop; printf "\n"; exit 130' INT TERM
}
install_traps

# ---------------------------------------------------------------- root / user
if [ "$(id -u)" -ne 0 ]; then
    title "$(tx "Administrator rights required" "Требуются права администратора")"
    info "$(tx "Now you will be asked for the local password of your Mac account (the one you use to log in)." "Сейчас потребуется ввести локальный пароль от вашей учётной записи macOS (тот, которым вы входите в систему).")"
    info "$(tx "Characters are not shown while you type, this is normal. Press Enter when done." "Символы при вводе не отображаются, это нормально. После ввода нажмите Enter.")"
    printf '\n'
    SUDO_PROMPT="$(tx "Mac account password: " "Пароль учётной записи Mac: ")"
    if [ -f "$0" ] && [ "$0" != "sh" ]; then
        exec sudo -p "$SUDO_PROMPT" sh "$0" "$@"
    fi
    SELF="$(curl -fsSL "$SCRIPT_URL?$(date +%s)")"
    if [ -z "$SELF" ]; then
        printf '%s%s%s\n' "$RED" "$(tx "Cannot download the script." "Не удалось загрузить скрипт.")" "$RESET"
        exit 1
    fi
    exec sudo -p "$SUDO_PROMPT" sh -c "$SELF" sh "$@"
fi

# The real user, whether started via "sudo sh", "sudo su" or "sudo sh -c ..."
TARGET_USER="${SUDO_USER:-}"
if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    TARGET_USER="$(stat -f%Su /dev/console 2>/dev/null)"
fi
if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    printf '%s ' "$(tx "Cannot detect the login user. Enter the user name whose Office data should be removed:" "Не удалось определить пользователя. Введите имя пользователя, у которого нужно удалить данные Office:")"
    read TARGET_USER < /dev/tty
fi
USER_HOME="$(dscl . -read "/Users/$TARGET_USER" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
if [ -z "$USER_HOME" ] || [ ! -d "$USER_HOME" ] || [ "$USER_HOME" = "/var/root" ]; then
    printf '%s%s%s\n' "$RED" "$(tx "Home directory of user '$TARGET_USER' not found." "Домашняя папка пользователя '$TARGET_USER' не найдена.")" "$RESET"
    exit 1
fi
detect_lang "$USER_HOME"

# Questions are read from the terminal, so it also works with "curl | sh".
if [ "${1:-}" != --scan ] && ! [ -r /dev/tty ]; then
    printf '%s\n' "$(tx "No terminal available for questions." "Нет терминала для вопросов.")"
    exit 1
fi

# ---------------------------------------------------------------- question helper
# ask "question" default(y|n) ["description"]
ask()
{
    printf '\n%s?%s %s%s%s\n' "$CYAN" "$RESET" "$BOLD" "$1" "$RESET"
    if [ -n "$3" ]; then
        printf '%s\n' "$3" | while IFS= read -r line; do
            printf '  %s%s%s\n' "$DETAIL" "$line" "$RESET"
        done
    fi
    if [ "$LANG_UI" = "ru" ]; then
        if [ "$2" = "y" ]; then hint="[Д/н]"; else hint="[д/Н]"; fi
    else
        if [ "$2" = "y" ]; then hint="[Y/n]"; else hint="[y/N]"; fi
    fi
    while :; do
        printf '  %s›%s %s%s%s ' "$YELLOW" "$RESET" "$YELLOW" "$hint" "$RESET"
        read answer < /dev/tty || exit 1
        case "$answer" in
            "") [ "$2" = "y" ]; return ;;
            y|Y|yes|YES|д|Д|да|Да|ДА) return 0 ;;
            n|N|no|NO|н|Н|нет|Нет|НЕТ) return 1 ;;
        esac
    done
}

# ---------------------------------------------------------------- delete helpers
# A container left with nothing but the system metadata file (macOS keeps it and
# does not let anyone remove it) holds no data: treat it as already gone.
NO_FDA=0
FDA_GRANTED_NOW=0   # 1 only when the user granted Full Disk Access during this run
is_hollow()
{
    [ -d "$1" ] || return 1
    hollow_out="$(find "$1" -mindepth 1 ! -name '.com.apple.containermanagerd.metadata.plist' 2>/dev/null)"
    [ $? -eq 0 ] && [ -z "$hollow_out" ]
}

is_personal() { printf '%s\n' "$PERSONAL" | grep -Fxq -- "$1"; }

# Microsoft Defender is not a part of Office: it is counted and confirmed separately.
is_defender_path()
{
    case "$1" in
        *"Microsoft Defender"*|*/Microsoft/Defender*|*com.microsoft.wdav*|*com.microsoft.fresno*|*/mdatp) return 0 ;;
    esac
    return 1
}

is_onedrive_path()
{
    case "${1##*/}" in
        *OneDrive*|*onedrive*) return 0 ;;
    esac
    return 1
}

delete()
{
    # Broad com.microsoft.office* preference globs must respect license refusal.
    case "$1" in
        "$LICENSE_PREFS/com.microsoft.office.licensing.plist"|"$LICENSE_PREFS/com.microsoft.office.licensingV2.plist") return 0 ;;
    esac
    case "$1" in
        "$USER_HOME/Library/Containers/"*|"$USER_HOME/Library/Group Containers/"*)
            is_hollow "$1" && return ;;
    esac
    if [ "$PROTECT_PERSONAL" -eq 1 ] && is_personal "$1"; then
        return
    fi
    if [ "$MODE" = "scan" ]; then
        if [ -e "$1" ] || [ -L "$1" ]; then
            if is_onedrive_path "$1"; then
                FOUND_ONEDRIVE=$((FOUND_ONEDRIVE + 1))
            elif is_defender_path "$1"; then
                FOUND_DEFENDER=$((FOUND_DEFENDER + 1))
            else
                case "$1" in
                    "$USER_HOME"/*) FOUND_PROFILE=$((FOUND_PROFILE + 1)) ;;
                    *) FOUND_SYSTEM=$((FOUND_SYSTEM + 1)) ;;
                esac
            fi
        fi
        return
    fi
    if is_onedrive_path "$1"; then
        [ "$DO_ONEDRIVE" -eq 1 ] || return
    elif is_defender_path "$1"; then
        [ "$DO_DEFENDER" -eq 1 ] || return
    else
        case "$1" in
            "$USER_HOME"/*) [ "$CLEAN_PROFILE" -eq 1 ] || return ;;
            *) [ "$DO_SYSTEM" -eq 1 ] || return ;;
        esac
    fi
    if [ -e "$1" ] || [ -L "$1" ]; then
        if [ "$AUTOMATIC" -eq 1 ] && ! physical_path "${1%/*}"; then
            warn "$(tx "Skipped unsafe path" "Пропущен небезопасный путь") $1"
            return 1
        fi
        if [ -n "$STEP_TITLE" ]; then
            title "$STEP_TITLE"
            STEP_TITLE=""
        fi
        spin_start "$(tx "Removing" "Удаление") $1"
        rm_err="$(rm -rf "$1" 2>&1)"
        rc=$?
        spin_stop
        if [ "$rc" -eq 0 ]; then
            ok "$1"
            REMOVED=$((REMOVED + 1))
        else
            case "$rm_err" in
                *"Operation not permitted"*|*"Permission denied"*)
                    fail "$(tx "Access denied by macOS" "macOS не дала доступ"): $1"
                    FAILED="$FAILED
$1" ;;
                *) fail "$(tx "Cannot remove" "Не удалось удалить") $1" ;;
            esac
        fi
    fi
}

deletefiles()   # deletefiles /path/prefix  -> removes /path/prefix*
{
    for file in "$1"*; do
        delete "$file"
    done
}

# Only Office-related bundle ids (not Edge, VS Code, Teams, Remote Desktop ...)
OFFICE_IDS="com.microsoft.Word com.microsoft.Excel com.microsoft.Powerpoint
com.microsoft.Outlook com.microsoft.onenote com.microsoft.office
com.microsoft.Office com.microsoft.autoupdate com.microsoft.errorreporting
com.microsoft.netlib com.microsoft.RMS com.microsoft.Messenger
com.microsoft.Communicator com.microsoft.openxml
com.microsoft.PowerPoint com.microsoft.outlook com.microsoft.excel com.microsoft.word
com.microsoft.OneNote"
ONEDRIVE_IDS="com.microsoft.OneDrive com.microsoft.onedrive"

deleteids()   # deleteids DIR "ID LIST"
{
    for id in $2; do
        deletefiles "$1/$id"
    done
}

as_user() { sudo -H -u "$TARGET_USER" "$@"; }

PERSONAL="$USER_HOME/Library/Group Containers/UBF8T346G9.Office
$USER_HOME/Library/Containers/com.microsoft.Outlook
$USER_HOME/Documents/Microsoft ~ Data
$USER_HOME/Documents/Microsoft User Data"

# ---------------------------------------------------------------- Dock
PLISTBUDDY=/usr/libexec/PlistBuddy
DOCK_PLIST="$USER_HOME/Library/Preferences/com.apple.dock.plist"
DOCK_REMOVED=0
DOCK_FAILED=0

# Dock arrays with app icons: pinned apps and the "recent applications" section.
DOCK_ARRAYS="persistent-apps recent-apps"

# Prints "array|index|name" for Dock icons of Office apps in array $1, highest index
# first (deleting from the end keeps the lower indexes valid).
dock_office_icons()
{
    arr="$1"
    [ -f "$DOCK_PLIST" ] && [ -x "$PLISTBUDDY" ] || return 0
    n="$(as_user "$PLISTBUDDY" -c "Print :$arr" "$DOCK_PLIST" 2>/dev/null | grep -c '^    Dict {')"
    [ "${n:-0}" -gt 0 ] || return 0
    i=$((n - 1))
    while [ "$i" -ge 0 ]; do
        url="$(as_user "$PLISTBUDDY" -c "Print :$arr:$i:tile-data:file-data:_CFURLString" "$DOCK_PLIST" 2>/dev/null)"
        name=""
        case "$url" in
            *"Microsoft%20Word.app"*) name="Microsoft Word" ;;
            *"Microsoft%20Excel.app"*) name="Microsoft Excel" ;;
            *"Microsoft%20PowerPoint.app"*) name="Microsoft PowerPoint" ;;
            *"Microsoft%20Outlook.app"*) name="Microsoft Outlook" ;;
            *"Microsoft%20OneNote.app"*) name="Microsoft OneNote" ;;
            */OneDrive.app*) name="OneDrive" ;;
        esac
        [ -n "$name" ] && printf '%s|%s|%s\n' "$arr" "$i" "$name"
        i=$((i - 1))
    done
}

remove_dock_icons()
{
    icons=""
    for arr in $DOCK_ARRAYS; do
        found="$(dock_office_icons "$arr")"
        [ -n "$found" ] && icons="$icons$found
"
    done
    icons="$(printf '%s' "$icons" | grep .)"
    [ -n "$icons" ] || return 0
    if [ "$MODE" = "scan" ]; then
        FOUND_SYSTEM=$((FOUND_SYSTEM + $(printf '%s\n' "$icons" | grep -vc '|OneDrive$')))
        FOUND_ONEDRIVE=$((FOUND_ONEDRIVE + $(printf '%s\n' "$icons" | grep -c '|OneDrive$')))
        return 0
    fi
    [ "$DO_SYSTEM" -eq 1 ] || [ "$DO_ONEDRIVE" -eq 1 ] || return 0
    title "Dock"
    while IFS='|' read -r arr idx name; do
        [ -n "$idx" ] || continue
        if [ "$name" = OneDrive ]; then
            [ "$DO_ONEDRIVE" -eq 1 ] || continue
        else
            [ "$DO_SYSTEM" -eq 1 ] || continue
        fi
        case "$arr" in
            recent-apps) where="$(tx "recent" "недавние")" ;;
            *) where="$(tx "pinned" "закреплена")" ;;
        esac
        if as_user "$PLISTBUDDY" -c "Delete :$arr:$idx" "$DOCK_PLIST" >/dev/null 2>&1; then
            ok "$(tx "Removed icon" "Удалена иконка"): $name ($where)"
            REMOVED=$((REMOVED + 1))
            DOCK_REMOVED=$((DOCK_REMOVED + 1))
        else
            fail "$(tx "Cannot remove icon" "Не удалось удалить иконку"): $name ($where)"
            DOCK_FAILED=$((DOCK_FAILED + 1))
        fi
    done <<EOF
$icons
EOF
    if [ "$DOCK_REMOVED" -gt 0 ]; then
        as_user killall cfprefsd >/dev/null 2>&1
        as_user killall Dock >/dev/null 2>&1
    fi
}

# ---------------------------------------------------------------- receipts and services
# Installer receipts of the Office packages (com.microsoft.package.*): the file mask
# alone does not catch them, "pkgutil --forget" removes them from the receipt database.
office_pkgs()
{
    pkgutil --pkgs 2>/dev/null |
        grep -Ei '^com\.microsoft\.(package|pkg)\.(office|word|excel|powerpoint|outlook|onenote|licensing|microsoft_(word|excel|powerpoint|outlook|onenote|office)|mau|autoupdate|microsoft_autoupdate)' |
        grep -Eiv 'teams|onedrive|defender'
}

onedrive_pkgs()
{
    pkgutil --pkgs 2>/dev/null | grep -Ei '^com\.microsoft\.(package|pkg)\..*onedrive'
}

# Installer receipts of Microsoft Defender (one package: com.microsoft.wdav*).
defender_pkgs()
{
    pkgutil --pkgs 2>/dev/null | grep -E '^com\.microsoft\.wdav'
}

forget_receipts()   # forget_receipts [office_pkgs|defender_pkgs]
{
    list_fn="${1:-office_pkgs}"
    pkgs="$("$list_fn")"
    [ -n "$pkgs" ] || return 0
    while IFS= read -r pkg; do
        [ -n "$pkg" ] || continue
        if [ "$MODE" = "scan" ]; then
            if [ "$list_fn" = "onedrive_pkgs" ]; then
                FOUND_ONEDRIVE=$((FOUND_ONEDRIVE + 1))
            elif [ "$list_fn" = "defender_pkgs" ]; then
                FOUND_DEFENDER=$((FOUND_DEFENDER + 1))
            else
                FOUND_SYSTEM=$((FOUND_SYSTEM + 1))
            fi
            continue
        fi
        if [ "$list_fn" = "onedrive_pkgs" ]; then
            [ "$DO_ONEDRIVE" -eq 1 ] || continue
        elif [ "$list_fn" = "defender_pkgs" ]; then
            [ "$DO_DEFENDER" -eq 1 ] || continue
        else
            [ "$DO_SYSTEM" -eq 1 ] || continue
        fi
        if [ -n "$STEP_TITLE" ]; then
            title "$STEP_TITLE"
            STEP_TITLE=""
        fi
        if pkgutil --forget "$pkg" >/dev/null 2>&1; then
            ok "pkgutil: $pkg"
            REMOVED=$((REMOVED + 1))
        else
            fail "pkgutil: $pkg"
        fi
    done <<EOF
$pkgs
EOF
}

# Unload background jobs and stop helper processes, otherwise they keep running
# (and may recreate files) until the next reboot.
stop_services()
{
    stopped=0
    if [ "$DO_ONEDRIVE" -eq 1 ]; then
        if launchctl print system/com.microsoft.onedriveupdaterdaemon >/dev/null 2>&1; then
            launchctl bootout system/com.microsoft.onedriveupdaterdaemon >/dev/null 2>&1
        fi
        pkill -x OneDrive >/dev/null 2>&1 && stopped=$((stopped + 1))
    fi
    [ "$DO_SYSTEM" -eq 1 ] || return 0
    for label in com.microsoft.office.licensing.helper com.microsoft.office.licensingV2.helper com.microsoft.office.licensingV3.helper \
                 com.microsoft.autoupdate.helper; do
        if launchctl print "system/$label" >/dev/null 2>&1; then
            launchctl bootout "system/$label" >/dev/null 2>&1
            stopped=$((stopped + 1))
        fi
    done
    uid="$(id -u "$TARGET_USER" 2>/dev/null)"
    if [ -n "$uid" ] && launchctl print "gui/$uid/com.microsoft.update.agent" >/dev/null 2>&1; then
        launchctl bootout "gui/$uid/com.microsoft.update.agent" >/dev/null 2>&1
        stopped=$((stopped + 1))
    fi
    for proc in "Microsoft AutoUpdate" "Microsoft Update Assistant" "Microsoft Error Reporting"; do
        pkill -x "$proc" >/dev/null 2>&1 && stopped=$((stopped + 1))
    done
    if [ "$stopped" -gt 0 ]; then
        title "$(tx "Background services" "Фоновые службы")"
        ok "$(tx "Stopped Microsoft background services and updaters:" "Остановлены фоновые службы и обновлялки Microsoft:") $stopped"
    fi
}

# ---------------------------------------------------------------- backup
# retry_files SRC DEST ERRORS: ditto reports a file it could not copy as
# "ditto: SRC/./relative/path: reason" and goes on with the rest of the tree. Such failures
# are often transient (EINTR "Interrupted system call", a file briefly held by a background
# process), so after a pass over the whole tree only these files are copied again, one by one
# with a pause. Prints the errors that remain (lines it cannot parse are passed through as is).
retry_files()
{
    printf '%s\n' "$3" | while IFS= read -r line; do
        case "$line" in
            "ditto: $1/"*) ;;
            *) printf '%s\n' "$line"; continue ;;
        esac
        f="${line#ditto: }"
        f="${f%: *}"
        rel="${f#"$1"/}"
        rel="${rel#./}"
        n=0
        err="$line"
        while [ -n "$err" ] && [ "$n" -lt 5 ]; do
            n=$((n + 1))
            sleep 1
            if out="$(ditto "$1/./$rel" "$2/$rel" 2>&1)" && [ -z "$out" ]; then
                err=""
            elif out="$(ditto --noextattr --noacl --norsrc --noqtn "$1/./$rel" "$2/$rel" 2>&1)" && [ -z "$out" ]; then
                err=""
            else
                err="${out:-ditto: $1/./$rel: copy failed}"
            fi
        done
        [ -n "$err" ] && printf '%s\n' "$err"
    done
}

do_backup()
{
    title "$(tx "Backup" "Резервная копия")"
    BACKUP="$USER_HOME/Desktop/OfficeUninstall-backup-$(date +%Y%m%d-%H%M%S)"
    if ! physical_path "$USER_HOME/Desktop" || ! mkdir -m 700 "$BACKUP"; then
        fail "$(tx "Cannot create a new Outlook backup folder." "Не удалось создать новую папку резервной копии Outlook.")"
        return 1
    fi
    COPIED=0
    COPY_FAILED=0
    # Outlook's background helpers keep its database open and may still be writing to it.
    for helper in "Microsoft Database Daemon" "Microsoft Outlook"; do
        pkill -x "$helper" >/dev/null 2>&1
    done
    sleep 1
    while IFS= read -r p; do
        if [ -e "$p" ]; then
            if ! physical_path "$p"; then
                COPY_FAILED=$((COPY_FAILED + 1))
                fail "$(tx "Unsafe Outlook path" "Небезопасный путь Outlook") $p"
                continue
            fi
            spin_start "$(tx "Copying" "Копирование") $p"
            dest="$BACKUP/$(basename "$p")"
            attempt=0
            rc=1
            while [ "$rc" -ne 0 ] && [ "$attempt" -lt 3 ]; do
                attempt=$((attempt + 1))
                [ "$attempt" -gt 1 ] && sleep 2
                copy_err="$(ditto "$p" "$dest" 2>&1)"
                rc=$?
                if [ "$rc" -ne 0 ]; then
                    # without extended attributes, ACLs and resource forks
                    copy_err="$(ditto --noextattr --noacl --norsrc --noqtn "$p" "$dest" 2>&1)"
                    rc=$?
                fi
                if [ "$rc" -ne 0 ] && [ -z "$copy_err" ]; then copy_err="ditto failed ($rc)"; fi
                # The system metadata file of a container is protected and never needed in a backup.
                real_err="$(printf '%s\n' "$copy_err" | grep -v 'containermanagerd.metadata.plist' | grep .)"
                if [ -n "$real_err" ]; then
                    # every attempt goes to the diagnostic log, not only the last one
                    {
                        printf '# %s: %s %s\n' "$p" "$(tx "attempt" "попытка")" "$attempt"
                        printf '%s\n' "$real_err"
                    } >> "$BACKUP/backup-attempts.log"
                    real_err="$(retry_files "$p" "$dest" "$real_err")"
                    if [ -n "$real_err" ]; then
                        {
                            printf '# %s: %s %s\n' "$p" "$(tx "left after the per-file retry of attempt" "осталось после поштучного повтора попытки")" "$attempt"
                            printf '%s\n' "$real_err"
                        } >> "$BACKUP/backup-attempts.log"
                    fi
                fi
                [ -z "$real_err" ] && rc=0
            done
            spin_stop
            if [ "$rc" -eq 0 ]; then
                ok "$p"
                COPIED=$((COPIED + 1))
            else
                fail "$(tx "Cannot copy" "Не удалось скопировать") $p"
                printf '%s\n' "$real_err" >> "$BACKUP/backup-errors.log"
                # keep the end of the line: the reason comes last
                printf '%s\n' "$real_err" | head -3 | while IFS= read -r line; do
                    info "  $(printf '%s' "$line" | awk '{ if (length($0) > 100) print "..." substr($0, length($0) - 96); else print }')"
                done
                COPY_FAILED=$((COPY_FAILED + 1))
            fi
        fi
    done <<EOF
$PERSONAL
EOF
    chown -R "$TARGET_USER" "$BACKUP" || return 1
    if [ "$COPIED" -gt 0 ]; then
        info "$(tx "Backup stored in" "Копия сохранена в") ${MAGENTA}${BACKUP}${RESET}"
        [ -f "$BACKUP/backup-errors.log" ] && info "$(tx "Files missing from the backup:" "Файлы, которых нет в копии:") ${MAGENTA}${BACKUP}/backup-errors.log${RESET}"
        if [ -f "$BACKUP/backup-attempts.log" ]; then
            [ -f "$BACKUP/backup-errors.log" ] || info "$(tx "Some files were copied only on a repeated attempt." "Часть файлов скопировалась только с повторной попытки.")"
            info "$(tx "Log of all copy attempts:" "Журнал всех попыток копирования:") ${MAGENTA}${BACKUP}/backup-attempts.log${RESET}"
        fi
    else
        rmdir "$BACKUP" 2>/dev/null
        if [ "$COPY_FAILED" -eq 0 ]; then
            info "$(tx "No Outlook data found, backup not needed." "Данные Outlook не найдены, копия не нужна.")"
        fi
    fi
    if [ "$COPY_FAILED" -gt 0 ]; then
        warn "$(tx "Backup is incomplete: some Outlook data could not be copied (reasons above)." "Резервная копия неполная: часть данных Outlook скопировать не удалось (причины выше).")"
        return 1
    fi
    return 0
}

# ---------------------------------------------------------------- Microsoft Defender
# Defender for Mac is installed as a single package (com.microsoft.wdav). The official
# uninstall script (it also deactivates the system extensions) is run first, then the
# leftovers are removed with the usual delete helpers. Needs the step title set by step().
DEFENDER_UNINSTALL="/Library/Application Support/Microsoft/Defender/uninstall/uninstall"

defender_present()
{
    [ -e "/Library/Application Support/Microsoft/Defender" ] && return 0
    ls -d /Applications/Microsoft\ Defender* >/dev/null 2>&1 && return 0
    [ -n "$(defender_pkgs)" ]
}

stop_defender()
{
    [ -n "$STEP_TITLE" ] && { title "$STEP_TITLE"; STEP_TITLE=""; }
    uid="$(id -u "$TARGET_USER" 2>/dev/null)"
    launchctl bootout system/com.microsoft.fresno >/dev/null 2>&1
    [ -n "$uid" ] && launchctl bootout "gui/$uid/com.microsoft.wdav.tray" >/dev/null 2>&1
    for proc in "Microsoft Defender" wdavdaemon wdavdaemon_enterprise wdavdaemon_unprivileged; do
        pkill -x "$proc" >/dev/null 2>&1
    done
    if [ -x "$DEFENDER_UNINSTALL" ]; then
        spin_start "$(tx "Running the Defender uninstaller" "Запуск деинсталлятора Defender")"
        un_err="$("$DEFENDER_UNINSTALL" </dev/null 2>&1)"
        rc=$?
        spin_stop
        if [ "$rc" -eq 0 ]; then
            ok "$(tx "Defender uninstaller finished" "Деинсталлятор Defender отработал")"
        else
            warn "$(tx "Defender uninstaller reported an error, leftovers will be removed by the script." "Деинсталлятор Defender сообщил об ошибке, остатки удалит скрипт.")"
            printf '%s\n' "$un_err" | head -3 | while IFS= read -r line; do
                info "  $line"
            done
        fi
    fi
}

remove_defender()
{
step "Microsoft Defender"
if [ "$MODE" != "scan" ] && [ "$DO_DEFENDER" -eq 1 ] && defender_present; then
    stop_defender
fi
deletefiles "/Applications/Microsoft Defender"
delete "/Library/Application Support/Microsoft/Defender"
deletefiles /Library/LaunchDaemons/com.microsoft.fresno
deletefiles /Library/LaunchDaemons/com.microsoft.wdav
deletefiles /Library/LaunchAgents/com.microsoft.wdav
deletefiles /Library/Preferences/com.microsoft.wdav
deletefiles "$USER_HOME/Library/Preferences/com.microsoft.wdav"
deletefiles "$USER_HOME/Library/Preferences/ByHost/com.microsoft.wdav"
deletefiles "$USER_HOME/Library/Caches/com.microsoft.wdav"
deletefiles "$USER_HOME/Library/Saved Application State/com.microsoft.wdav"
delete /Library/Logs/Microsoft/mdatp
delete /usr/local/bin/mdatp
forget_receipts defender_pkgs
if [ "$MODE" != "scan" ] && [ "$DO_DEFENDER" -eq 1 ]; then
    if systemextensionsctl list 2>/dev/null | grep -qi 'com\.microsoft\.wdav'; then
        [ -n "$STEP_TITLE" ] && { title "$STEP_TITLE"; STEP_TITLE=""; }
        warn "$(tx "Defender system extensions are still registered. They disappear after a restart; if not: System Settings > General > Login Items & Extensions > Endpoint Security Extensions." "Системные расширения Defender всё ещё зарегистрированы. Они исчезнут после перезагрузки; если нет: Системные настройки > Основные > Объекты входа и расширения > Расширения Endpoint Security.")"
    fi
fi
}

# ---------------------------------------------------------------- system licenses
# /var is itself a symlink on macOS. Use its physical location throughout.
V3_DAEMON=/Library/LaunchDaemons/com.microsoft.office.licensingV3.helper.plist
V3_HELPER=/Library/PrivilegedHelperTools/com.microsoft.office.licensingV3.helper
LICENSE_STORE=/Library/Microsoft/Office/Licenses
LICENSE_PREFS=/Library/Preferences
LICENSE_VAULT=/private/var/root
PERPETUAL_COUNT=0
LICENSE_MOVED=0
LICENSE_SKIPPED=0

physical_path()
(
    case "$1" in /*) ;; *) return 1 ;; esac
    path=$1
    while [ "$path" != / ]; do
        [ ! -L "$path" ] || return 1
        path=${path%/*}
        [ -n "$path" ] || break
    done
)

# A version is one path component. Never use arbitrary backup names as paths.
license_path()
{
    case "$1" in
        com.microsoft.office.licensing.plist|com.microsoft.office.licensingV2.plist)
            printf '%s/%s\n' "$LICENSE_PREFS" "$1" ;;
        version-*)
            case "${1#version-}" in ''|.*|*[!a-zA-Z0-9._-]*) return 1 ;; esac
            printf '%s/%s/Perpetual\n' "$LICENSE_STORE" "${1#version-}" ;;
        *) return 1 ;;
    esac
}

license_files()
(
    physical_path "$1" || return 1
    case "$2" in
        version-*)
            [ -d "$1" ] || return 1
            # Reject links, special files and failed traversals. Count even hidden files.
            bad=$(find "$1" ! -type d ! -type f -print 2>/dev/null) || return 1
            [ -z "$bad" ] || return 1
            marks=$(find "$1" -type f -exec sh -c 'for f do printf x; done' sh {} + 2>/dev/null) || return 1
            printf '%s\n' "${#marks}" ;;
        *) [ -f "$1" ] || return 1; printf '1\n' ;;
    esac
)

license_scan()
{
    PERPETUAL_COUNT=0
    LICENSE_SKIPPED=0
    LICENSE_ITEMS=""
    PLIST_COUNT=0
    for key in com.microsoft.office.licensing.plist com.microsoft.office.licensingV2.plist; do
        source_path=$(license_path "$key")
        [ -e "$source_path" ] || [ -L "$source_path" ] || continue
        if license_files "$source_path" "$key" >/dev/null && signature=$(stat -f '%d:%i:%m' "$source_path"); then
            PLIST_COUNT=$((PLIST_COUNT + 1))
            LICENSE_ITEMS="$LICENSE_ITEMS $key:$signature"
        else
            LICENSE_SKIPPED=1
        fi
    done
    if ! physical_path "$LICENSE_STORE"; then
        LICENSE_SKIPPED=1
        return 0
    fi
    for version_dir in "$LICENSE_STORE"/*; do
        if [ -L "$version_dir" ]; then LICENSE_SKIPPED=1; continue; fi
        source_path="$version_dir/Perpetual"
        [ -e "$source_path" ] || [ -L "$source_path" ] || continue
        key="version-${version_dir##*/}"
        if ! license_path "$key" >/dev/null || ! count=$(license_files "$source_path" "$key") ||
           ! signature=$(stat -f '%d:%i:%m' "$source_path"); then
            LICENSE_SKIPPED=1
            continue
        fi
        [ "$count" -gt 0 ] || continue
        PERPETUAL_COUNT=$((PERPETUAL_COUNT + count))
        LICENSE_ITEMS="$LICENSE_ITEMS $key:$signature"
    done
}

office_closed()
{
    for proc in "Microsoft Word" "Microsoft Excel" "Microsoft PowerPoint" "Microsoft Outlook" "Microsoft OneNote"; do
        pgrep -x "$proc" >/dev/null 2>&1
        if [ "$?" -ne 1 ]; then
            warn "$(tx "Save your work and quit Office before continuing." "Сохраните документы и закройте Office перед продолжением.") $proc"
            return 1
        fi
    done
    return 0
}

# Same-volume rename preserves the original inode, permissions, owner and ACL.
# mv -n can report success after skipping a conflict, so check both endpoints.
move_license()
(
    from=$1
    to=$2
    key=$3
    before=$(license_files "$from" "$key") && [ "$before" -gt 0 ] || return 1
    physical_path "$to" && [ -d "${to%/*}" ] && [ ! -e "$to" ] || return 1
    if [ -n "${4:-}" ]; then
        [ "$4" = "$(stat -f '%d:%i:%m' "$from")" ] || return 1
    fi
    identity=$(stat -f '%d:%i:%u:%g:%p' "$from") || return 1
    [ "${identity%%:*}" = "$(stat -f '%d' "${to%/*}")" ] || return 1
    mv -n "$from" "$to" || return 1
    [ ! -e "$from" ] && [ ! -L "$from" ] &&
        [ "$identity" = "$(stat -f '%d:%i:%u:%g:%p' "$to")" ] &&
        [ "$before" = "$(license_files "$to" "$key")" ]
)

isolate_licenses()
{
    [ -n "$LICENSE_ITEMS" ] || return 0
    [ "$AUTOMATIC" -eq 1 ] || ask "$(tx "Move Office licenses to a private backup?" "Перенести лицензии Office в защищённую резервную папку?")" n \
        "$(tx "Office may require reactivation for all users of this Mac." "Всем пользователям этого Mac может потребоваться повторная активация Office.")" || return 0
    [ "$AUTOMATIC" -eq 1 ] || office_closed || return 1
    if ! physical_path "$LICENSE_VAULT" ||
       ! backup=$(mktemp -d "$LICENSE_VAULT/OfficeUninstall-Licenses.XXXXXXXX") ||
       ! chmod 700 "$backup"; then
        fail "$(tx "Cannot create the license backup. No licenses were moved." "Не удалось создать резервную папку. Лицензии не перенесены.")"
        return 1
    fi
    info "$(tx "License backup" "Резервная папка лицензий"): $backup"
    for entry in $LICENSE_ITEMS; do
        key=${entry%%:*}
        if source_path=$(license_path "$key") &&
           move_license "$source_path" "$backup/$key" "$key" "${entry#*:}"; then
            LICENSE_MOVED=$((LICENSE_MOVED + 1))
            ok "$source_path"
        else
            fail "$(tx "License move failed. Returning files from this backup." "Ошибка переноса лицензий. Возвращаем файлы из этой резервной папки.")"
            return_licenses
            return 1
        fi
    done
}

# Used both for automatic recovery and an explicitly requested restore.
return_licenses()
{
    errors=0
    for saved in "$backup"/*; do
        [ -e "$saved" ] || [ -L "$saved" ] || continue
        key=${saved##*/}
        if dest=$(license_path "$key") && move_license "$saved" "$dest" "$key"; then
            ok "$dest"
        else
            warn "$(tx "Conflict or unsafe path. Check the backup and original location." "Конфликт или небезопасный путь. Проверьте резервную и исходную папки.")"
            errors=1
        fi
    done
    return "$errors"
}

valid_backup()
(
    backup=$1
    case "${backup##*/}" in OfficeUninstall-Licenses.????????) ;; *) return 1 ;; esac
    [ "${backup%/*}" = "$LICENSE_VAULT" ] && physical_path "$backup" &&
        [ -d "$backup" ] && [ "$(stat -f '%u:%OLp' "$backup")" = "$(id -u):700" ] || return 1
)

restore_licenses()
{
    backup=${1%/}
    valid_backup "$backup" || return 1
    ask "$(tx "Restore Office licenses for all users?" "Восстановить лицензии Office для всех пользователей?")" n \
        "$(tx "Existing licenses will be kept." "Существующие лицензии останутся на месте.") $backup" || return 0
    office_closed || return 1
    return_licenses
}

# ---------------------------------------------------------------- removal
# Also used in scan mode (MODE=scan) to find out what exists before asking questions.
remove_all()
{
step "$(tx "Applications" "Приложения")"
delete "/Applications/Microsoft Office 2011"
for a in Communicator Messenger Outlook Excel OneNote PowerPoint Word; do
    delete "/Applications/Microsoft $a.app"
done

step "$(tx "Preferences and helpers" "Настройки и вспомогательные службы")"
deleteids "$USER_HOME/Library/Preferences" "$OFFICE_IDS"
deleteids "$USER_HOME/Library/Preferences/ByHost" "$OFFICE_IDS"
deleteids "/Library/Preferences" "$OFFICE_IDS"
delete "$USER_HOME/Library/Preferences/Microsoft/Office 2011"
delete /Library/LaunchDaemons/com.microsoft.office.licensing.helper.plist
delete /Library/LaunchDaemons/com.microsoft.office.licensingV2.helper.plist
delete /Library/LaunchDaemons/com.microsoft.autoupdate.helper.plist
delete /Library/PrivilegedHelperTools/com.microsoft.office.licensing.helper
delete /Library/PrivilegedHelperTools/com.microsoft.office.licensingV2.helper
delete /Library/PrivilegedHelperTools/com.microsoft.autoupdate.helper
delete /Library/LaunchAgents/com.microsoft.update.agent.plist
delete "$V3_DAEMON"
delete "$V3_HELPER"
if [ "$MODE" = scan ]; then license_scan; fi

step "$(tx "Containers" "Контейнеры")"
for c in errorreporting Excel netlib.shipassertprocess Office.setupassistant \
         Office365ServiceV2 Powerpoint RMS-XPCService Word onenote.mac; do
    delete "$USER_HOME/Library/Containers/com.microsoft.$c"
done
for g in UBF8T346G9.ms UBF8T346G9.OfficeOsfWebHost; do
    delete "$USER_HOME/Library/Group Containers/$g"
done

step "Application Support, $(tx "caches, logs" "кэши, логи")"
delete "/Library/Application Support/Microsoft/MAU2.0"
delete "/Library/Application Support/Microsoft/MERP2.0"
delete "/Library/Application Support/Microsoft/Office"
delete "$USER_HOME/Library/Application Support/Microsoft/Office"
for app in "Microsoft Communicator" "Microsoft Messenger" "Microsoft Outlook" \
           "Microsoft Excel" "Microsoft OneNote" "Microsoft PowerPoint" "Microsoft Word"; do
    deletefiles "$USER_HOME/Library/Application Support/CrashReporter/$app"
    deletefiles "$USER_HOME/Library/Logs/DiagnosticReports/$app"
    deletefiles "/Library/Logs/DiagnosticReports/$app"
done
deleteids "$USER_HOME/Library/Saved Application State" "$OFFICE_IDS"
deleteids "$USER_HOME/Library/Caches" "$OFFICE_IDS"
delete "$USER_HOME/Library/Caches/Microsoft Office"

step "$(tx "Automator, receipts, fonts" "Automator, чеки установки, шрифты")"
while IFS= read -r action; do
    [ -n "$action" ] && delete "/Library/Automator/$action"
done <<'AUTOMATOR'
Add Attachments to Outlook Messages.action
Add Content to Word Documents.action
Add Document Properties Page to Word Documents.action
Add New Sheet to Workbooks.action
Add Table of Contents to Word Documents.action
Add Watermark to Word Documents.action
Apply Animation to PowerPoint Slide Parts.action
Apply Font Format Settings to Word Documents.action
AutoFormat Data in Excel Workbooks.action
Bring Word Documents to Front.action
Close Excel Workbooks.action
Close Outlook Items.action
Close PowerPoint Presentations.action
Close Word Documents.action
Combine Excel Files.action
Combine PowerPoint Presentations.action
Combine Word Documents.action
Compare Word Documents.action
Convert Format of Excel Files.action
Convert Format of PowerPoint Presentations.action
Convert Format of Word Documents.action
Convert PowerPoint Presentations to Movies.action
Convert Word Content Object to Text Object.caction
Copy Excel Workbook Content to the Clipboard.action
Copy PowerPoint Slides to the Clipboard.action
Copy Word Document Content to the Clipboard.action
Create List from Data in Workbook.action
Create New Excel Workbook.action
Create New Outlook Mail Message.action
Create New PowerPoint Presentation.action
Create New Word Document.action
Create PowerPoint Picture Slide Shows.action
Create Table from Data in Workbook.action
Delete Outlook Items.action
Find and Replace Text in Word Documents.action
Flag Word Documents for Follow Up.action
Forward Outlook Mail Messages.action
Get Content from Word Documents.action
Get Images from PowerPoint Slides.action
Get Images from Word Documents.action
Get Parent Presentations of Slides.action
Get Parent Workbooks.action
Get Selected Content from Excel Workbooks.action
Get Selected Content from Word Documents.action
Get Selected Outlook Items.action
Get Selected Text from Outlook Items.action
Get Text From Outlook Mail Messages.action
Get Text from Word Documents.action
Import Text Files to Excel Workbook.action
Insert Captions into Word Documents.action
Insert Content into Outlook Mail Messages.action
Insert Content into Word Documents.action
Insert New PowerPoint Slides.action
Mark Outlook Mail Message as a To Do Item.action
Office.definition
Open Excel Workbooks.action
Open Outlook Items.action
Open PowerPoint Presentations.action
Open Word Documents.action
Paste Clipboard Content into Excel Workbooks.action
Paste Clipboard Content into Outlook Items.action
Paste Clipboard Content into PowerPoint Presentations.action
Paste Clipboard Content into Word Documents.action
Play PowerPoint Slide Shows.action
Print Excel Workbooks.action
Print Outlook Messages.action
Print PowerPoint Presentations.action
Print Word Documents.action
Protect Word Documents.action
Quit Excel.action
Quit Outlook.action
Quit PowerPoint.action
Quit Word.action
Reply to Outlook Mail Messages.action
Save Excel Workbooks.action
Save Outlook Draft Messages.action
Save Outlook Items as Files.action
Save Outlook Messages as Files.action
Save PowerPoint Presentations.action
Save Word Documents.action
Search Outlook Items.action
Select Cells in Excel Workbooks.action
Select PowerPoint Slides.action
Send Outgoing Outlook Mail Messages.action
Set Category of Outlook Items.action
Set Document Settings.action
Set Excel Workbook Properties.action
Set Footer for PowerPoint Slides.action
Set Outlook Contact Properties.action
Set PowerPoint Slide Layout.action
Set PowerPoint Slide Transition Settings.action
Set Security Options for Word Documents.action
Set Text Case in Word Documents.action
Set Word Document Properties.action
Sort Data in Excel Workbooks.action
AUTOMATOR
delete /Library/Automator/Office.definition
deletefiles /Library/Receipts/Office2011_
deletefiles /Library/Receipts/Office2016_
deletefiles /Library/Receipts/Office2019_
deletefiles /private/var/db/receipts/com.microsoft.office
forget_receipts
delete /Library/Fonts/Microsoft
deletefiles "/Library/Internet Plug-Ins/SharePoint"

step "OneDrive"
forget_receipts onedrive_pkgs
delete /Applications/OneDrive.app
delete /Library/LaunchDaemons/com.microsoft.onedriveupdaterdaemon.plist
delete "$USER_HOME/Library/Containers/com.microsoft.onedrive.findersync"
for g in UBF8T346G9.OfficeOneDriveSyncIntegration UBF8T346G9.OneDriveStandaloneSuite; do
    delete "$USER_HOME/Library/Group Containers/$g"
done
deleteids "$USER_HOME/Library/Preferences" "$ONEDRIVE_IDS"
deleteids "/Library/Preferences" "$ONEDRIVE_IDS"
deleteids "$USER_HOME/Library/Caches" "$ONEDRIVE_IDS"
deletefiles "$USER_HOME/Library/Application Support/CrashReporter/OneDrive"
deletefiles "$USER_HOME/Library/Logs/DiagnosticReports/OneDrive"
deletefiles "/Library/Logs/DiagnosticReports/OneDrive"
delete "$USER_HOME/Library/Cookies/com.microsoft.onedrive.binarycookies"
delete "$USER_HOME/Library/Cookies/com.microsoft.onedriveupdater.binarycookies"

remove_dock_icons

remove_defender

if [ "$MODE" = "scan" ] || [ "$CLEAN_PROFILE" -eq 1 ]; then
    step "$(tx "Outlook data" "Данные Outlook")"
    while IFS= read -r p; do
        if [ "$MODE" = run ] && [ "$KEEP_MAIL" -eq 1 ] && [ -e "$p" ] &&
           ! mail_copy_matches "$p"; then
            warn "$(tx "Outlook data changed or has no verified backup. Keeping it." "Данные Outlook изменились или нет проверенной копии. Оставляем их на месте.")"
            continue
        fi
        delete "$p"
    done <<EOF
$PERSONAL
EOF
fi
step_end
}

# ---------------------------------------------------------------- keychain
# Stream metadata only. A failed or interrupted dump must never authorize a
# deletion, even when security already wrote part of a keychain to stdout.
keychain_rows()
{
    { as_user security dump-keychain 2>&1 && printf '\nEND-OF-DUMP\n'; } | LC_ALL=C awk -v automatic="$AUTOMATIC" '
        function value(s) {
            sub(/^[^=]*=/, "", s)
            if (s == "<NULL>") return ""
            if (s !~ /^"[^"]*"$/ || s ~ /[|[:cntrl:]\\\\]/) { invalid=1; return "" }
            return substr(s, 2, length(s)-2)
        }
        function flush(    scope, pair, identity, low, category, target) {
            if (!kind) return
            scope=chain SUBSEP kind SUBSEP acct
            pair=scope SUBSEP service
            accounts[scope]++
            pairs[pair]++
            identity=(kind=="genp" && acct ~ /^Microsoft Office Identities (Cache|Settings) [23]$/)
            low=tolower(service " " label)
            # Never use the broad interactive keyword search for unattended entries.
            target=((identity && service=="") || (kind=="genp" &&
                    (service=="OneAuthAccount" || service ~ /^Microsoft Office Identities (Cache|Settings) [23]$/)))
            if ((target || (!automatic && low ~ /microsoft|adal|msal|oneauth|office|onedrive/)) &&
                low !~ /edge|teams|remote desktop/) {
                n++
                # Only known categories and a masked account hint go to the terminal.
                category="Microsoft"
                if (low ~ /office/) category="Office"
                if (low ~ /onedrive/) category="OneDrive"
                if (low ~ /adal/) category="ADAL"
                if (low ~ /msal/) category="MSAL"
                if (low ~ /oneauth/) category="OneAuth"
                if (service=="OneAuthAccount") category=service
                if (!(chain in chains)) chains[chain]=++chainCount
                rows[n]=kind "|" chain "|" service "|" acct "|" label "|" category "|" chains[chain]
                scopes[n]=scope
                keys[n]=pair
                accountOnly[n]=(identity && service=="" && seenService)
                eligible[n]=(!invalid && seenService==1 && seenAccount==1 && seenLabel<=1 && chain ~ /^\// && acct!="" &&
                             (service!="" || accountOnly[n]) &&
                             !(tolower(label) ~ /oneauthaccount/ && service==""))
            }
            kind=service=acct=label=""
            seenService=seenAccount=seenLabel=invalid=0
        }
        /^security:/ { failed=1 }
        /^keychain:/ {
            flush()
            chain=$0
            sub(/^keychain:[[:space:]]*/, "", chain)
            chain=value("=" chain)
            next
        }
        /^class:/ {
            flush()
            if ($2=="\"genp\"") kind="genp"
            if ($2=="\"inet\"") kind="inet"
            next
        }
        !kind { next }
        /^[[:space:]]*"svce"[[:space:]]*</ && kind=="genp" { service=value($0); seenService++ }
        /^[[:space:]]*"srvr"[[:space:]]*</ && kind=="inet" { service=value($0); seenService++ }
        /^[[:space:]]*"acct"[[:space:]]*</ { acct=value($0); seenAccount++ }
        /^[[:space:]]*("labl"|0x00000007)[[:space:]]*</ { label=value($0); seenLabel++ }
        END {
            if (failed || $0!="END-OF-DUMP") exit 1
            flush()
            for (i=1; i<=n; i++) {
                matches=accountOnly[i] ? accounts[scopes[i]] : pairs[keys[i]]
                print (eligible[i] && matches==1 ? "yes" : "skip") "|" rows[i]
            }
        }
    '
}

keychain_scan()
{
    KC_COUNT=0
    KC_ROWS=$(keychain_rows)
    KC_RC=$?
    if [ "$KC_RC" -ne 0 ]; then
        KC_ROWS=""
        return 1
    fi
    if [ -n "$KC_ROWS" ]; then
        KC_COUNT=$(printf '%s\n' "$KC_ROWS" | awk 'END {print NR}')
    fi
    return 0
}

# Match the same selector, including its source keychain, without exposing it
# in reports. The label is not part of security's deletion selector.
keychain_match()
{
    while IFS='|' read -r allowed kind chain service account label _; do
        [ "$kind" = "$kc_kind" ] && [ "$chain" = "$kc_chain" ] &&
            [ "$account" = "$kc_account" ] && [ "$service" = "$kc_service" ] || continue
        [ "$1" = any ] || { [ "$allowed" = yes ] && [ "$label" = "$kc_label" ]; }
        return
    done <<EOF
$KC_ROWS
EOF
    return 1
}

keychain_delete()
{
    case "$kc_kind" in
        genp) set -- delete-generic-password ;;
        inet) set -- delete-internet-password ;;
        *) return 1 ;;
    esac
    if [ -n "$kc_service" ]; then
        set -- "$@" -s "$kc_service"
    fi
    as_user security "$@" -a "$kc_account" "$kc_chain" >/dev/null 2>&1
}

# Run all file operations in the user-owned BlobStore without root privileges.
oneauth_files()
{
    case "$1" in ''|.*|*[!a-zA-Z0-9._-]*) return 1 ;; esac
    blob="$USER_HOME/Library/Group Containers/UBF8T346G9.com.microsoft.oneauth/BlobStore"
    probe=${2:-move}
    found=0
    physical_path "$blob" || return 1
    [ -d "$blob" ] || return 0
    set -- "$blob/${1}_avatar_metadata" "$blob/${1}_substrate_profile" "$blob/${1}_substrate_profile_metadata"
    for part do
        [ ! -L "$part" ] || return 1
        [ -f "$part" ] && found=$((found + 1))
    done
    [ "$probe" = count ] && return 0
    [ "$found" -gt 0 ] || return 0
    [ "$AUTOMATIC" -eq 1 ] || ask "$(tx "Move this account’s OneAuth profile files to a backup?" "Перенести файлы профиля OneAuth этой учётной записи в резервную папку?")" n \
        "$(tx "Files: $found. This may sign you out of other apps." "Файлов: $found. Возможен выход из других приложений.")" || return 0
    as_user sh -c '
        home=$1
        shift
        umask 077
        folder=$(mktemp -d "$home/OfficeUninstall-OneAuth.XXXXXXXX") || exit 1
        printf "%s\n" "$folder"
        for file do
            [ -f "$file" ] && [ ! -L "$file" ] || continue
            target="$folder/${file##*/}"
            mv -n "$file" "$target" && [ -f "$target" ] && [ ! -e "$file" ] || exit 1
        done
    ' sh "$USER_HOME" "$@" 2>/dev/null
}

keychain_cleanup()
{
    title "$(tx "Keychain" "Связка ключей")"
    info "$(tx "Passwords are not read. macOS may ask you to allow the removal." "Пароли не читаются. macOS может запросить разрешение на удаление.")"
    kc_deleted=0
    kc_skipped=0
    kc_unavailable=0
    kc_number=0
    # The here-document holds the original selection while KC_ROWS is refreshed.
    while IFS='|' read -r kc_safe kc_kind kc_chain kc_service kc_account kc_label category chain_number; do
        [ -n "$kc_safe" ] || continue
        kc_number=$((kc_number + 1))
        if [ "$kc_safe" != yes ]; then
            warn "$(tx "Ambiguous or incomplete entry skipped" "Пропущена неоднозначная или неполная запись") #$kc_number"
            kc_skipped=$((kc_skipped + 1))
            continue
        fi
        case "$kc_account" in
            "Microsoft Office Identities Cache "[23]|"Microsoft Office Identities Settings "[23]) desc=$kc_account ;;
            *)
                hint=$(printf '%s\n' "${kc_account%%@*}" | awk '{
                    if (length > 4) print substr($0,1,2) "…" substr($0,length-1)
                    else print "…" substr($0,length)
                }')
                desc="$category ($hint)" ;;
        esac
        desc="$(tx "Keychain" "Связка") #$chain_number · $desc"
        if [ "$AUTOMATIC" -ne 1 ] && ! ask "$(tx "Delete this keychain entry?" "Удалить эту запись связки ключей?")" n "#$kc_number $desc"; then
            kc_skipped=$((kc_skipped + 1))
            continue
        fi
        if ! keychain_scan; then
            kc_unavailable=$((kc_unavailable + 1))
        elif ! keychain_match unique; then
            warn "$(tx "Entry changed or no longer unique. Skipped." "Запись изменилась или перестала быть уникальной. Пропускаем.")"
            kc_skipped=$((kc_skipped + 1))
        elif keychain_delete && keychain_scan && ! keychain_match any; then
            ok "$(tx "Deleted" "Удалено")"
            if [ "$kc_kind" = genp ] && [ "$kc_service" = OneAuthAccount ]; then
                if ! oneauth_files "$kc_account"; then
                    warn "$(tx "OneAuth files could not be isolated safely." "Не удалось безопасно перенести файлы OneAuth.")"
                    AUTH_FAILED=1
                fi
            fi
            kc_deleted=$((kc_deleted + 1))
            REMOVED=$((REMOVED + 1))
        else
            fail "$(tx "Removal failed or could not be verified." "Удаление не выполнено или не подтверждено.")"
            kc_unavailable=$((kc_unavailable + 1))
        fi
    done <<EOF
$KC_ROWS
EOF
    if keychain_scan; then
        remaining=$KC_COUNT
    else
        remaining="?"
        warn "$(tx "Keychain unavailable." "Связка ключей недоступна.")"
    fi
    if [ "$kc_unavailable" -gt 0 ] || [ "$KC_RC" -ne 0 ]; then AUTH_FAILED=1; fi
    info "$(tx "Deleted" "Удалено"): $kc_deleted · $(tx "Skipped" "Пропущено"): $kc_skipped · $(tx "Unavailable or unverified" "Недоступно или не подтверждено"): $kc_unavailable · $(tx "Remaining" "Осталось"): $remaining"
}

# ---------------------------------------------------------------- disk access
# Name of the terminal app for hints (Terminal.app sets TERM_PROGRAM=Apple_Terminal).
terminal_app_name()
{
    case "${TERM_PROGRAM:-}" in
        ""|Apple_Terminal) printf 'Terminal' ;;
        iTerm.app) printf 'iTerm' ;;
        *) printf '%s' "$TERM_PROGRAM" ;;
    esac
}

# Full Disk Access check: the TCC database can only be read with it.
can_read_tcc()
{
    [ -e "/Library/Application Support/com.apple.TCC/TCC.db" ] || return 0
    head -c 1 "/Library/Application Support/com.apple.TCC/TCC.db" >/dev/null 2>&1
}

# macOS does not show a dialog for Full Disk Access and does not let a program grant
# it: open the Full Disk Access pane, wait, check again. Asked once, before the scan,
# so the separate "access data of other apps" prompts do not appear later.
# Restarting the terminal is not required: choose "Later" if macOS offers it.
ensure_disk_access()
{
    can_read_tcc && return 0
    app="$(terminal_app_name)"
    title "$(tx "Disk access for $app" "Доступ к диску для $app")"
    warn "$(tx "To find all Office leftovers macOS needs Full Disk Access for $app." "Чтобы найти все следы Office, macOS требуется «Полный доступ к диску» для $app.")"
    info "$(tx "Without it macOS hides the contents of app folders, asks for access to each app's data separately and some data cannot be found or removed." "Без него macOS скрывает содержимое папок приложений, отдельно спрашивает доступ к данным каждого приложения, а часть данных не найти и не удалить.")"
    if ask "$(tx "Open System Settings and grant access now?" "Открыть Системные настройки и выдать доступ сейчас?")" y; then
        as_user open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" >/dev/null 2>&1
        info "$(tx "1. In the window that opened, enable the switch next to $app" "1. В открывшемся окне включите переключатель рядом с $app")"
        info "$(tx "   (if it is not listed: '+' > Applications > Utilities > $app)." "   (если его нет в списке: «+» → Программы → Утилиты → $app).")"
        info "$(tx "2. If macOS offers 'Quit & Reopen', choose 'Later'. Restarting $app is NOT needed." "2. Если macOS предложит «Завершить и открыть снова», выберите «Позже». Перезапускать $app НЕ нужно.")"
        info "$(tx "3. Come back here and press Enter." "3. Вернитесь сюда и нажмите Enter.")"
        tries=0
        while [ "$tries" -lt 3 ]; do
            tries=$((tries + 1))
            printf '  %s›%s %s' "$YELLOW" "$RESET" "$(tx "Press Enter when access is granted... " "Нажмите Enter, когда доступ выдан... ")"
            read -r _ < /dev/tty || exit 1
            if can_read_tcc; then
                printf '  %s✓ %s%s\n' "$GREEN" "$(tx "Access granted." "Доступ получен.")" "$RESET"
                FDA_GRANTED_NOW=1
                return 0
            fi
            warn "$(tx "Access is not visible to the script yet. Make sure the switch next to $app is on." "Скрипт пока не видит доступ. Убедитесь, что переключатель рядом с $app включён.")"
        done
        info "$(tx "If the switch is on but access is still not active, quit $app (Cmd+Q), open it again and run the script again." "Если переключатель включён, а доступа всё нет, закройте $app (Cmd+Q), откройте снова и запустите скрипт ещё раз.")"
    fi
    if ask "$(tx "Continue without access?" "Продолжить без доступа?")" n \
    "$(tx "macOS will ask for access to app data separately, part of the data may not be removed or backed up." "macOS будет отдельно спрашивать доступ к данным приложений, часть данных может не удалиться и не попасть в резервную копию.")"; then
        NO_FDA=1
        return 0
    fi
    printf '\n'
    info "$(tx "Stopped. Grant Full Disk Access to $app and run the script again." "Остановлено. Выдайте $app «Полный доступ к диску» и запустите скрипт снова.")"
    exit 0
}

# ---------------------------------------------------------------- access retry
# macOS protects other apps' data (TCC): Terminal may need the user's permission.
retry_failed()
{
    attempt=0
    while [ -n "$FAILED" ] && [ "$attempt" -lt 3 ]; do
        attempt=$((attempt + 1))
        count="$(printf '%s\n' "$FAILED" | grep -c .)"
        title "$(tx "Access to some items was denied" "Доступ к части элементов не получен")"
        info "$(tx "Items not removed: $count." "Не удалено элементов: $count.")"
        if [ "$attempt" -eq 1 ]; then
            info "$(tx "If macOS showed 'Terminal wants to access data of other apps', click Allow." "Если macOS показала окно «Терминал запрашивает доступ к данным других приложений», нажмите «Разрешить».")"
        else
            info "$(tx "Grant Full Disk Access: System Settings > Privacy & Security > Full Disk Access > enable Terminal." "Выдайте полный доступ к диску: Системные настройки > Конфиденциальность и безопасность > Полный доступ к диску > включите Терминал.")"
            info "$(tx "If macOS offers 'Quit & Reopen', choose 'Later': restarting is not needed." "Если macOS предложит «Завершить и открыть снова», выберите «Позже»: перезапуск не нужен.")"
            if ask "$(tx "Open the Full Disk Access settings now?" "Открыть настройки полного доступа к диску?")" y; then
                as_user open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" >/dev/null 2>&1
            fi
        fi
        ask "$(tx "Try to remove these items again?" "Повторить удаление этих элементов?")" y || return 0
        pending="$FAILED"
        FAILED=""
        while IFS= read -r p; do
            [ -n "$p" ] && delete "$p"
        done <<EOF
$pending
EOF
    done
}

# ---------------------------------------------------------------- workflows
license_report()
{
    info "$(tx "License files" "Файлы лицензий") · Perpetual: $PERPETUAL_COUNT · plist: $PLIST_COUNT"
    if [ "$LICENSE_SKIPPED" -eq 1 ]; then
        warn "$(tx "Some license paths are unsafe or unreadable and were skipped." "Часть путей лицензий небезопасна или недоступна и пропущена.")"
    fi
    v3=0
    [ -f "$V3_DAEMON" ] && v3=$((v3 + 1))
    [ -f "$V3_HELPER" ] && v3=$((v3 + 1))
    pkgutil --pkg-info com.microsoft.pkg.licensing.v3 >/dev/null 2>&1 && v3=$((v3 + 1))
    info "Licensing V3: $v3/3 ($(tx "daemon, helper, receipt" "служба, помощник, чек установки"))"
}

keychain_report()
{
    if [ "$KC_RC" -eq 0 ]; then
        info "$(tx "Keychain entries" "Записей в связке ключей"): $KC_COUNT"
    else
        warn "$(tx "Keychain unavailable (locked or no graphical session)." "Связка ключей недоступна (заблокирована или нет графической сессии).")"
    fi
}

offer_keychain()
{
    if [ "$KC_COUNT" -gt 0 ] && ask "$(tx "Delete selected Microsoft / Office keychain entries?" "Удалить выбранные записи Microsoft / Office из связки ключей?")" n \
        "$(tx "Confirm each entry separately. This may sign you out of other apps." "Каждую запись нужно подтвердить отдельно. Возможен выход из других приложений.")"; then
        office_closed || return 1
        keychain_cleanup
        return "$AUTH_FAILED"
    fi
}

scan_office()
{
    FOUND_SYSTEM=0
    FOUND_PROFILE=0
    FOUND_PERSONAL=0
    FOUND_ONEDRIVE=0
    FOUND_DEFENDER=0
    spin_start "$(tx "Checking what is installed..." "Проверяем, что есть на компьютере...")"
    MODE=scan
    remove_all
    MODE=run
    while IFS= read -r p; do
        [ -e "$p" ] && FOUND_PERSONAL=$((FOUND_PERSONAL + 1))
    done <<EOF
$PERSONAL
EOF
    # Keep widget candidates separate from the deletion list.
    widgets=0
    for widget in "$USER_HOME/Library/Containers"/com.microsoft.*[Ww]idget*; do
        [ -e "$widget" ] || continue
        case "${widget##*/}" in
            com.microsoft.Outlook.*|com.microsoft.Word.*|com.microsoft.Excel.*|com.microsoft.Powerpoint.*|com.microsoft.PowerPoint.*|com.microsoft.OneNote.*|com.microsoft.Office.*)
                widgets=$((widgets + 1)) ;;
        esac
    done
    keychain_scan
    spin_stop
    title "$(tx "Check result" "Результат проверки")"
    info "$(tx "System components found" "Найдено системных компонентов"): $FOUND_SYSTEM"
    info "$(tx "Items in the user profile" "Элементов в профиле пользователя"): $FOUND_PROFILE ($(tx "Outlook data" "данные Outlook"): $FOUND_PERSONAL)"
    info "$(tx "OneDrive components found" "Найдено компонентов OneDrive"): $FOUND_ONEDRIVE"
    info "$(tx "Microsoft Defender components found" "Найдено компонентов Microsoft Defender"): $FOUND_DEFENDER"
    info "$(tx "Widget containers" "Контейнеры виджетов"): $widgets ($(tx "report only" "только проверка"))"
    license_report
    keychain_report
}

# Verify the contents of every original Outlook folder before allowing removal.
# Container metadata is maintained by macOS and deliberately excluded by do_backup.
mail_copy_matches()
(
    [ -n "$BACKUP" ] || return 1
    copy="$BACKUP/${1##*/}"
    physical_path "$1" && physical_path "$copy" && [ -d "$copy" ] &&
        diff -qr -x .com.apple.containermanagerd.metadata.plist "$1" "$copy" >/dev/null 2>&1
)

mail_backup_verified()
{
    KEEP_MAIL=1
    BACKUP=""
    [ "$FOUND_PERSONAL" -gt 0 ] || { PROTECT_PERSONAL=1; return 0; }
    do_backup && [ "$COPIED" -eq "$FOUND_PERSONAL" ] || return 1
    checked=0
    while IFS= read -r original; do
        [ -e "$original" ] || continue
        mail_copy_matches "$original" || return 1
        checked=$((checked + 1))
    done <<EOF
$PERSONAL
EOF
    [ "$checked" -eq "$FOUND_PERSONAL" ]
}

# Check only the three files belonging to each selected account, including after
# its keychain record is gone. Do not look up arbitrary files by a partial ID.
oneauth_count()
{
    ONEAUTH_COUNT=0
    identities=0
    accounts=0
    skipped=0
    while IFS='|' read -r safe kind chain service account rest; do
        [ -n "$safe" ] || continue
        if [ "$safe" != yes ]; then skipped=$((skipped + 1)); continue; fi
        if [ "$service" != OneAuthAccount ]; then identities=$((identities + 1)); continue; fi
        accounts=$((accounts + 1))
        oneauth_files "$account" count || return 1
        ONEAUTH_COUNT=$((ONEAUTH_COUNT + found))
    done <<EOF
$1
EOF
    info "Office Identities: $identities · OneAuthAccount: $accounts · $(tx "Skipped" "Пропущено"): $skipped"
    info "$(tx "Matching OneAuth files" "Файлы выбранных учётных записей OneAuth"): $ONEAUTH_COUNT"
}

auto_scan()
{
    if [ "$1" = --reset ]; then
        license_scan
        keychain_scan
        license_report
        keychain_report
    else
        scan_office
    fi
    [ "$KC_RC" -eq 0 ] && [ "$LICENSE_SKIPPED" -eq 0 ]
}

automatic_cleanup()
{
    AUTOMATIC=1
    if [ "$1" != --reset ] && ! can_read_tcc; then
        fail "$(tx "Grant Full Disk Access to your terminal before automatic removal." "Перед автоматическим удалением предоставьте терминалу полный доступ к диску.")"
        return 1
    fi
    auto_scan "$1" || return 1
    selected_rows=$KC_ROWS
    if ! oneauth_count "$selected_rows"; then
        fail "$(tx "Cannot safely identify OneAuth files. Use selective removal." "Не удалось безопасно определить файлы OneAuth. Используйте выборочное удаление.")"
        return 1
    fi
    if [ -z "$LICENSE_ITEMS" ] && [ "$KC_COUNT" -eq 0 ] &&
       [ "$FOUND_PROFILE" -eq 0 ] && [ "$FOUND_SYSTEM" -eq 0 ]; then
        info "$(tx "Nothing to remove in this scenario." "Для этого сценария ничего не найдено.")"
        return 0
    fi
    title "$(tx "Planned changes" "Что изменится")"
    case "$1" in
        --reset)
            info "$(tx "Keep Office, Outlook mail and services." "Приложения Office, почта Outlook и службы останутся на месте.")" ;;
        --keep-mail)
            info "$(tx "Back up Outlook to the Desktop and verify it before removing Office, MAU and the local profile." "Сначала скопируем Outlook на Рабочий стол и проверим копию. Затем удалим Office, MAU и локальный профиль.")" ;;
        --clean)
            warn "$(tx "Remove Office, MAU and the local profile. Local Outlook mail will be permanently deleted without a backup." "Удалим Office, MAU и локальный профиль. Локальная почта Outlook будет удалена безвозвратно без резервной копии.")" ;;
    esac
    info "$(tx "Keep OneDrive and Defender." "OneDrive и Defender останутся на месте.")"
    warn "$(tx "Move system licenses to a backup. Reactivation may be required for all users." "Перенесём системные лицензии в резервную папку. Повторная активация может потребоваться всем пользователям.")"
    warn "$(tx "Delete unique Office Identities and OneAuthAccount entries for every account in this profile and move matching OneAuth files to backups. This may sign you out of other apps." "Удалим однозначно определённые записи Office Identities и OneAuthAccount для всех учётных записей этого профиля и перенесём связанные файлы OneAuth в резервные папки. Возможен выход из других приложений.")"
    ask "$(tx "Apply these changes?" "Выполнить эти действия?")" n || return 0
    office_closed || return 1
    if [ "$1" = --keep-mail ]; then
        if ! mail_backup_verified; then
            fail "$(tx "Could not verify the Outlook backup. Removal cancelled." "Не удалось проверить копию Outlook. Удаление отменено.")"
            return 1
        fi
        office_closed || return 1
    fi
    isolate_licenses || return 1
    if [ "$1" != --reset ]; then
        DO_SYSTEM=1
        CLEAN_PROFILE=1
        stop_services
        remove_all
    fi
    if [ "$KC_COUNT" -gt 0 ]; then keychain_cleanup; fi

    title "$(tx "Verification" "Повторная проверка")"
    info "$(tx "Items removed" "Удалено элементов"): $REMOVED · $(tx "License items moved" "Перенесено объектов лицензий"): $LICENSE_MOVED"
    if ! auto_scan "$1" || ! oneauth_count "$selected_rows" ||
       [ "$AUTH_FAILED" -ne 0 ] || [ "$KC_COUNT" -ne 0 ] || [ "$ONEAUTH_COUNT" -ne 0 ] ||
       [ -n "$LICENSE_ITEMS" ] || [ "$FOUND_PROFILE" -ne 0 ] || [ "$FOUND_SYSTEM" -ne 0 ]; then
        warn "$(tx "Cleanup incomplete. Review the remaining items above." "Очистка не завершена. Проверьте оставшиеся элементы выше.")"
        return 1
    fi
    if [ "$1" = --reset ]; then
        ok "$(tx "No targeted license or sign-in entries remain. For LTSC, run your organization’s VL Serializer." "Проверенные лицензии и записи входа больше не найдены. Для LTSC запустите корпоративный VL Serializer.")"
    else
        ok "$(tx "Office cleanup complete. Restart before reinstalling." "Очистка Office завершена. Перезагрузите Mac перед переустановкой.")"
    fi
}

choose_license_backup()
{
    set --
    for folder in "$LICENSE_VAULT"/OfficeUninstall-Licenses.????????; do
        valid_backup "$folder" || continue
        [ -n "$(find "$folder" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ] || continue
        set -- "$@" "$folder"
        info "$#. $folder"
    done
    if [ "$#" -eq 0 ]; then
        info "$(tx "No license backups found." "Резервных копий лицензий нет.")"
        return 0
    fi
    printf '%s ' "$(tx "Backup number (Enter to cancel)" "Номер копии (Enter для отмены)")"
    IFS= read -r choice < /dev/tty || return 1
    case "$choice" in ''|0) return 0 ;; esac
    number=0
    for folder do
        number=$((number + 1))
        if [ "$choice" = "$number" ]; then
            restore_licenses "$folder"
            return
        fi
    done
    fail "$(tx "Unknown backup number." "Копии с таким номером нет.")"
    return 1
}

show_menu()
{
    title "$(tx "Choose a scenario" "Выберите сценарий")"
    info "$(tx "1. Diagnostics only" "1. Диагностика без изменений")"
    info "$(tx "2. Reset licenses and sign-in" "2. Сброс лицензий и авторизации")"
    info "$(tx "3. Uninstall Office and back up Outlook mail" "3. Удаление Office с резервной копией почты Outlook")"
    info "$(tx "4. Uninstall Office and delete local mail" "4. Удаление Office начисто, включая локальную почту")"
    info "$(tx "5. Selective removal (including optional OneDrive and Defender)" "5. Выборочное удаление (в том числе OneDrive и Defender)")"
    info "$(tx "6. Restore licenses" "6. Восстановление лицензий")"
    info "$(tx "0. Exit" "0. Выход")"
}

return_to_menu()
{
    while :; do
        printf '\n  %s ' "$(tx "Return to the menu? [Enter = menu, 0 = exit]" "Вернуться в меню? [Enter — меню, 0 — выход]")"
        IFS= read -r answer < /dev/tty || return 1
        case "$answer" in
            ''|1|y|Y|yes|YES|д|Д|да|Да|ДА) return 0 ;;
            0|n|N|no|NO|н|Н|нет|Нет|НЕТ) return 1 ;;
        esac
    done
}

# Isolate all choices, counters and exit paths for one run. POSIX subshells
# reset signal handlers, so install spinner cleanup here as well.
run_menu_choice()
(
    install_traps
    case "$1" in
        1) run_mode --scan ;;
        2) run_mode --reset ;;
        3) run_mode --keep-mail ;;
        4) run_mode --clean ;;
        5) run_mode --uninstall ;;
        6) choose_license_backup ;;
    esac
)

scenario_menu()
{
    show_menu
    while :; do
        printf '  %s ' "$(tx "Choice [0]" "Ваш выбор [0]")"
        IFS= read -r choice < /dev/tty || return 1
        case "$choice" in
            ''|0) return 0 ;;
            [1-6]) run_menu_choice "$choice"; result=$? ;;
            *) warn "$(tx "Enter a number from 0 to 6." "Введите число от 0 до 6.")"; continue ;;
        esac
        [ "$result" -lt 128 ] || return "$result"
        return_to_menu || return "$result"
        show_menu
    done
}

run_mode()
{
    if [ "$#" -eq 0 ]; then scenario_menu; exit $?; fi
    case "$1" in
        --reset|--keep-mail|--clean)
            if [ "$#" -eq 1 ]; then
                automatic_cleanup "$1"
                exit $?
            fi ;;
        --uninstall) [ "$#" -eq 1 ] && selective_uninstall ;;
        --scan)
            if [ "$#" -eq 1 ]; then
                scan_office
                [ "$LICENSE_SKIPPED" -eq 0 ] || exit 1
                exit "$KC_RC"
            fi ;;
        --reset-licenses)
            if [ "$#" -eq 1 ]; then
                license_scan
                license_report
                isolate_licenses || exit 1
                exit "$LICENSE_SKIPPED"
            fi ;;
        --restore-licenses)
            if [ "$#" -eq 2 ]; then
                restore_licenses "$2" && exit 0
                fail "$(tx "License restore incomplete. Check the backup path and conflicts." "Восстановление лицензий не завершено. Проверьте путь резервной папки и конфликты.")"
                exit 1
            fi ;;
        --reset-auth)
            if [ "$#" -eq 1 ]; then
                keychain_scan
                keychain_report
                offer_keychain || exit 1
                exit "$KC_RC"
            fi ;;
    esac
    printf '%s\n' 'sh office_uninstaller.sh [--scan | --reset | --keep-mail | --clean | --reset-licenses | --restore-licenses DIR | --reset-auth | --uninstall]' >&2
    exit 2
}

selective_uninstall()
{
office_closed || exit 1

# Full Disk Access first: without it macOS hides the contents of app containers and the
# scan cannot find all leftovers.
ensure_disk_access
printf '\n'
if [ "$NO_FDA" -eq 1 ]; then
    info "$(tx "macOS may ask: 'Terminal wants to access data of other apps'. Click Allow: nothing is removed at this step." "macOS может спросить: «Терминал запрашивает доступ к данным других приложений». Нажмите «Разрешить»: на этом шаге ничего не удаляется.")"
fi
scan_office

if [ -z "$LICENSE_ITEMS" ] && [ "$LICENSE_SKIPPED" -eq 0 ] && [ "$widgets" -eq 0 ] && [ "$FOUND_ONEDRIVE" -eq 0 ] && [ "$FOUND_SYSTEM" -eq 0 ] && [ "$FOUND_PROFILE" -eq 0 ] && [ "$FOUND_DEFENDER" -eq 0 ] && [ "$KC_COUNT" -eq 0 ] && [ "$KC_RC" -eq 0 ]; then
    printf '\n%s%s%s%s\n\n' "$BOLD" "$GREEN" "$(tx "No traces of Microsoft Office or Defender found, nothing to remove." "Следов Microsoft Office и Defender не найдено, удалять нечего.")" "$RESET"
    exit 0
fi

# ---- 2. questions, only about what was found
DO_BACKUP=0
if [ "$FOUND_PROFILE" -gt 0 ] && ask "$(tx "Remove the user profile data of Office?" "Удалить данные Office из пользовательского профиля?")" n \
"$(tx "Found: $FOUND_PROFILE item(s) in $USER_HOME/Library (settings, containers, caches, local Outlook data).
Without removing them Office leftovers may stay in your profile." "Найдено: $FOUND_PROFILE элемент(ов) в $USER_HOME/Library (настройки, контейнеры, кэши, локальные данные Outlook).
Если их не удалять, в профиле могут остаться следы Office.")"; then
    CLEAN_PROFILE=1
    if [ "$FOUND_PERSONAL" -gt 0 ] && ask "$(tx "Save a backup copy of Outlook data to the Desktop first?" "Сохранить резервную копию данных Outlook на Рабочий стол?")" y \
    "$(tx "Local mail archives cannot be restored after removal." "Локальные почтовые архивы после удаления не восстановить.")"; then
        DO_BACKUP=1
    fi
fi

if [ "$FOUND_SYSTEM" -gt 0 ] && ask "$(tx "Remove Microsoft Office and all other components?" "Удалить Microsoft Office и все остальные компоненты?")" y \
"$(tx "Found: $FOUND_SYSTEM component(s): applications, settings and licensing helpers, containers,
Application Support, caches and logs, Automator actions, receipts and fonts." "Найдено компонентов: $FOUND_SYSTEM: приложения, настройки и службы лицензирования, контейнеры,
Application Support, кэши и логи, действия Automator, чеки установки и шрифты.")"; then
    DO_SYSTEM=1
fi

if [ "$FOUND_ONEDRIVE" -gt 0 ] && ask "$(tx "Remove OneDrive and its settings?" "Удалить OneDrive и его настройки?")" n; then
    DO_ONEDRIVE=1
fi

if [ "$FOUND_DEFENDER" -gt 0 ] && ask "$(tx "Remove Microsoft Defender?" "Удалить Microsoft Defender?")" n \
"$(tx "Found: $FOUND_DEFENDER component(s): application, background services, settings, logs and the installer receipt.
Defender is not a part of Office: the computer will have no Defender protection after this." "Найдено компонентов: $FOUND_DEFENDER: приложение, фоновые службы, настройки, логи и чек установки.
Defender не входит в Office: после удаления компьютер останется без защиты Defender.")"; then
    DO_DEFENDER=1
fi

# ---- 3. removal
isolate_licenses || exit 1
if [ "$CLEAN_PROFILE" -eq 1 ] || [ "$DO_SYSTEM" -eq 1 ] || [ "$DO_DEFENDER" -eq 1 ] || [ "$DO_ONEDRIVE" -eq 1 ]; then
    if [ "$DO_BACKUP" -eq 1 ] && ! do_backup; then
        if ! ask "$(tx "Remove Outlook data without a complete backup?" "Удалить данные Outlook без полной резервной копии?")" n \
        "$(tx "Check the reasons above (Full Disk Access for Terminal, restart Terminal) and run the script again." "Проверьте причины выше (полный доступ к диску для Terminal, перезапуск Terminal) и запустите скрипт снова.")"; then
            PROTECT_PERSONAL=1
            info "$(tx "Outlook data will be kept." "Данные Outlook будут сохранены.")"
        fi
    fi
    if [ "$CLEAN_PROFILE" -eq 1 ] && [ "$NO_FDA" -eq 1 ]; then
        printf '\n'
        warn "$(tx "macOS may show: 'Terminal wants to access data of other apps'. Click Allow, otherwise app containers cannot be removed." "macOS может показать окно «Терминал запрашивает доступ к данным других приложений». Нажмите «Разрешить», иначе контейнеры приложений не удалятся.")"
    fi
    stop_services
    remove_all
    retry_failed
fi
if [ "$FOUND_PROFILE" -gt 0 ] && [ "$CLEAN_PROFILE" -eq 0 ]; then
    printf '\n'
    warn "$(tx "User profile was not touched (settings, caches, Outlook data)." "Пользовательский профиль не затронут (настройки, кэши, данные Outlook).")"
fi

# ---- 4. keychain
offer_keychain || AUTH_FAILED=1

# ---------------------------------------------------------------- summary
if [ "$REMOVED" -gt 0 ]; then
    printf '\n%s%s%s %s%s\n' "$BOLD" "$GREEN" "$(tx "Done. Items removed:" "Готово. Удалено элементов:")" "$REMOVED" "$RESET"
else
    printf '\n%s\n' "$(tx "Nothing was removed." "Ничего не удалено.")"
fi

if [ "$LICENSE_MOVED" -gt 0 ]; then
    info "$(tx "License items moved" "Перенесено объектов лицензий"): $LICENSE_MOVED"
fi
if [ "$REMOVED" -gt 0 ] || [ "$KC_COUNT" -gt 0 ] || [ "$KC_RC" -ne 0 ]; then
    title "$(tx "Finish the uninstall manually" "Завершите удаление вручную")"
    if [ "$KC_COUNT" -gt 0 ] || [ "$KC_RC" -ne 0 ]; then
        info "$(tx "Review remaining Office Identities Cache and Settings (2 or 3) in Keychain Access before making any changes." "В «Связке ключей» проверьте оставшиеся записи Office Identities Cache и Settings версий 2 и 3 перед изменениями.")"
    fi
    if [ "$REMOVED" -gt 0 ]; then
        if [ "$DOCK_FAILED" -gt 0 ]; then
            info "$(tx "- Remove Office icons from the Dock (right-click > Options > Remove from Dock)." "- Уберите значки Office из Dock (правый клик > Параметры > Удалить из Dock).")"
        fi
        info "$(tx "- Restarting the computer is recommended, especially before reinstalling Office (not required otherwise)." "- Перезагрузка рекомендуется, особенно перед повторной установкой Office (в остальных случаях необязательна).")"
    fi
fi
# Full Disk Access is a broad permission: suggest taking it back, but only if this run asked for it.
if [ "$FDA_GRANTED_NOW" -eq 1 ]; then
    title "$(tx "Disk access" "Доступ к диску")"
    info "$(tx "Full Disk Access for $(terminal_app_name) was needed only while the script ran." "Доступ к диску для $(terminal_app_name) был нужен только на время работы скрипта.")"
    info "$(tx "You can turn it off: System Settings > Privacy & Security > Full Disk Access > switch off $(terminal_app_name)." "Его можно отключить: Системные настройки > Конфиденциальность и безопасность > Полный доступ к диску > выключите переключатель рядом с $(terminal_app_name).")"
fi
printf '\n'
exit "$AUTH_FAILED"
}

# ---------------------------------------------------------------- main
[ -t 1 ] && clear
title "$(tx "Microsoft Office for Mac uninstaller" "Удаление Microsoft Office для Mac")"
info "$(tx "Versions: 2021 / 2024 / 365 (2011 / 2016 / 2019 not tested)" "Версии: 2021 / 2024 / 365 (2011 / 2016 / 2019 не проверялись)")"
info "$(tx "User" "Пользователь"): $TARGET_USER"
info "$(tx "Home" "Домашняя папка"): $USER_HOME"
info "$(tx "Language" "Язык"): $LANG_UI   $(tx "Script version" "Версия скрипта"): $SCRIPT_VERSION"

run_mode "$@"
