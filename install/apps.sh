#!/bin/bash
# Point macOS apps at the settings kept in this repo. Safe to re-run.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

failed=0

echo "Linking VS Code settings"
vscode_user="$HOME/Library/Application Support/Code/User"
link_file "$DOTFILES/vscode/settings.json" "$vscode_user/settings.json" || failed=1
link_file "$DOTFILES/vscode/keybindings.json" "$vscode_user/keybindings.json" || failed=1

# iTerm2 reads com.googlecode.iterm2.plist from a custom folder when told to.
echo "Pointing iTerm2 at the settings in $DOTFILES"
if [ "$(defaults read com.googlecode.iterm2 PrefsCustomFolder 2>/dev/null)" = "$DOTFILES" ] &&
    [ "$(defaults read com.googlecode.iterm2 LoadPrefsFromCustomFolder 2>/dev/null)" = "1" ]; then
    echo "  ok       iTerm2 already loads settings from $DOTFILES"
else
    defaults write com.googlecode.iterm2 PrefsCustomFolder -string "$DOTFILES" || failed=1
    defaults write com.googlecode.iterm2 LoadPrefsFromCustomFolder -bool true || failed=1
    echo "  set      iTerm2 will load settings from $DOTFILES"
    if pgrep -x iTerm2 >/dev/null 2>&1; then
        echo "  note     iTerm2 is running; quit and reopen it to load them"
    fi
fi

# BetterTouchTool: the app itself is offered in the install/brews.sh checklist
# (downloaded from folivora.ai), the licence comes from Dropbox (it must not
# live in this public repo), and the shortcuts come from BetterTouchTool's own
# iCloud sync.
echo "Setting up BetterTouchTool"
btt_support="$HOME/Library/Application Support/BetterTouchTool"
if [ ! -d "/Applications/BetterTouchTool.app" ]; then
    echo "  skip     BetterTouchTool is not installed"
elif [ -e "$btt_support/bettertouchtool.bttlicense" ]; then
    echo "  ok       BetterTouchTool is already registered"
else
    btt_license=""
    for candidate in "$HOME/Dropbox/"*.bettertouchtool; do
        if [ -e "$candidate" ]; then
            btt_license="$candidate"
            break
        fi
    done
    if [ -z "$btt_license" ]; then
        echo "  note     no *.bettertouchtool licence in ~/Dropbox yet; once Dropbox"
        echo "           has synced, re-run this script or double-click the licence"
    elif open -a BetterTouchTool "$btt_license"; then
        echo "  opened   $btt_license in BetterTouchTool to register it"
    else
        echo "  failed   could not open $btt_license in BetterTouchTool"
        failed=1
    fi
fi
if [ -d "/Applications/BetterTouchTool.app" ] &&
    [ "$(defaults read com.hegenberg.BetterTouchTool BTTDropboxSyncActive 2>/dev/null)" != "1" ]; then
    echo "  note     to bring your shortcuts over, turn on sync in BetterTouchTool's"
    echo "           settings and choose iCloud (needs iCloud Drive on the same Apple ID)"
fi

# find_app NAME.app
# Prints the app's path in ~/Applications or /Applications; fails if in neither.
find_app() {
    local dir
    for dir in "$HOME/Applications" /Applications; do
        if [ -d "$dir/$1" ]; then
            echo "$dir/$1"
            return 0
        fi
    done
    return 1
}

# Markdown: QLMarkdown renders .md on spacebar (Quick Look); QuickMD opens it on
# double-click. Both are offered in install/brews.sh.
echo "Setting up Markdown viewing"
qlmarkdown_ext="org.sbarex.QLMarkdown.QLExtension"
if ! qlmarkdown_app="$(find_app QLMarkdown.app)"; then
    echo "  skip     QLMarkdown is not installed"
elif pluginkit -mA -p com.apple.quicklook.preview 2>/dev/null | grep -q "$qlmarkdown_ext"; then
    echo "  ok       QLMarkdown Quick Look preview is registered"
else
    # macOS only registers an app's Quick Look extension after the app first runs.
    open -g "$qlmarkdown_app" && sleep 3
    osascript -e 'quit app "QLMarkdown"' >/dev/null 2>&1
    qlmanage -r >/dev/null 2>&1
    if pluginkit -mA -p com.apple.quicklook.preview 2>/dev/null | grep -q "$qlmarkdown_ext"; then
        echo "  set      QLMarkdown Quick Look preview registered"
    else
        echo "  note     QLMarkdown preview isn't registered yet; turn it on in System Settings >"
        echo "           General > Login Items & Extensions > Quick Look, or log out and back in"
    fi
fi

quickmd_id="pl.falami.studio.QuickMD"
if ! find_app QuickMD.app >/dev/null; then
    echo "  skip     QuickMD is not installed"
elif ! command -v duti >/dev/null 2>&1; then
    echo "  failed   duti is not installed (install/brews.sh); can't make QuickMD the .md default"
    failed=1
elif duti -x md 2>/dev/null | grep -qx "$quickmd_id"; then
    echo "  ok       QuickMD opens .md files"
elif duti -s "$quickmd_id" net.daringfireball.markdown all; then
    echo "  set      QuickMD opens .md files"
else
    echo "  failed   could not make QuickMD the default for .md"
    failed=1
fi

# Thaw (menu bar manager): only chosen settings are kept here. Its preferences
# also hold state the app manages itself (display IDs, snapshots, the icon
# layout, which names work apps), so the whole file is not tracked. To track
# another setting, change it in Thaw, find it with `defaults read
# com.stonerl.Thaw`, and add it below. Values are written the way
# `plutil -extract KEY raw` prints them: true/false, numbers, and for -data
# keys the text Thaw stores in them (Thaw keeps some settings as JSON).
thaw_settings=(
    # KEY                       TYPE    VALUE
    SimpleMode                  -bool   false
    MenuBarArrangementMode      -int    1
    SettingsAppearance          -int    3
    EnableAlwaysHiddenSection   -bool   true
    EnableNativeAppHiding       -bool   true
    EnableSwapBar               -bool   false
    SwapOnThawIconClick         -bool   false
    ShowOnScroll                -bool   false
    ShowSearchShortcutBar       -bool   false
    ShowDockIconWithSettings    -bool   true
    TempShowInterval            -float  8
    IceIcon                     -data   '{"name":"Dot","visible":{"catalog":{"_0":"DotStroke"}},"hidden":{"catalog":{"_0":"DotFill"}}}'
    SUEnableAutomaticChecks     -bool   true
    SUAutomaticallyUpdate       -bool   true
)

# thaw_value PLIST KEY TYPE
# Prints KEY's current value from PLIST (Thaw's exported preferences) in the
# form used in thaw_settings; prints nothing if the key isn't set.
thaw_value() {
    local raw
    raw="$(printf '%s' "$1" | plutil -extract "$2" raw -o - - 2>/dev/null)" || return 0
    case "$3" in
        -float) printf '%g' "$raw" ;;
        -data) printf '%s' "$raw" | base64 -D ;;
        *) printf '%s' "$raw" ;;
    esac
}

echo "Setting up Thaw"
# On macOS 27 Thaw must run from /Applications, or macOS drops its icon from
# the menu bar while items are hidden. Homebrew installs it to ~/Applications
# (see cask_appdir in brews.sh), which this account can write to; moving it is
# left to a Finder drag, which can ask for an admin password. Once moved, the
# cask is detached so Homebrew doesn't chase a stale copy (Thaw updates itself).
if [ -d "$HOME/Applications/Thaw.app" ]; then
    echo "  note     Thaw must run from /Applications on macOS 27, or its icon can"
    echo "           vanish. Quit Thaw, drag it from the Finder window just opened"
    echo "           into /Applications, open it, then re-run this script"
    open -R "$HOME/Applications/Thaw.app"
elif [ -d "/Applications/Thaw.app" ] && load_brew && brew list --cask -1 2>/dev/null | grep -qx thaw; then
    if detach_cask thaw; then
        echo "  detached thaw (Homebrew no longer manages /Applications/Thaw.app)"
    else
        echo "  failed   could not detach thaw from Homebrew"
        failed=1
    fi
fi
if ! find_app Thaw.app >/dev/null; then
    echo "  skip     Thaw is not installed"
else
    thaw_changed=0
    thaw_plist="$(defaults export com.stonerl.Thaw - 2>/dev/null)"
    for ((i = 0; i < ${#thaw_settings[@]}; i += 3)); do
        key="${thaw_settings[i]}" type="${thaw_settings[i + 1]}" value="${thaw_settings[i + 2]}"
        write_value="$value"
        if [ "$type" = -data ]; then
            write_value="$(printf '%s' "$value" | xxd -p | tr -d '\n')"
        fi
        if [ "$(thaw_value "$thaw_plist" "$key" "$type")" = "$value" ]; then
            echo "  ok       $key"
        elif defaults write com.stonerl.Thaw "$key" "$type" "$write_value"; then
            echo "  set      $key"
            thaw_changed=1
        else
            echo "  failed   could not set $key"
            failed=1
        fi
    done
    if [ "$thaw_changed" = 1 ] && pgrep -x Thaw >/dev/null 2>&1; then
        echo "  note     Thaw is running; quit and reopen it to load the new settings"
    fi
fi

exit $failed
