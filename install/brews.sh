#!/bin/bash
# Install Homebrew formulae, apps and fonts, plus the few apps that have to be
# downloaded directly. Shows a checklist of everything
# not yet installed so you can choose; pass --yes to install it all unprompted.
# Safe to re-run: anything already installed is skipped, and one failing
# package doesn't stop the rest.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

load_brew || { echo "Homebrew not found; run install/brew.sh first"; exit 1; }

# --yes (or -y) installs everything without showing the checklist.
assume_yes=0
for arg in "$@"; do
    case "$arg" in
        -y | --yes) assume_yes=1 ;;
    esac
done

# cli tools
formulae=(
    fnm
    python
    neovim
    tree-sitter-cli # nvim-treesitter needs it to build parsers
    bat
    fzf
    ack
    tree
    wget
    ripgrep
    go
    rename
    git-lfs
    gh
    duti            # sets default apps per file type (install/apps.sh)
    # git
    # hub
    # git-flow
    # heroku/brew/heroku
    # reattach-to-user-namespace
    # tmux
    # zsh
    # highlight
    # z
    # markdown
)

# Apps go to ~/Applications (see cask_appdir below). A cask from a third-party
# tap is written as TAP/CASK and must also be listed in trusted_casks.
casks=(
    dropbox
    claude                      # Claude desktop app (claude.ai)
    claude-code                 # Claude Code CLI
    # bettertouchtool           # Homebrew installs aren't supported; see downloads below
    firefox
    google-chrome
    handbrake
    iterm2
    # microsoft-office
    # omnifocus
    slack
    spotify
    steam
    visual-studio-code
    thaw                        # Thaw, menu bar manager (maintained fork of Ice)
    # jordanbaird-ice           # Ice; broken on macOS 27, replaced by thaw
    # dozer                     # no longer in Homebrew
    # microsoft-teams
    figma
    qlmarkdown                  # Quick Look (spacebar) preview for Markdown
    b451c/quickmd/quickmd       # QuickMD, read-only Markdown viewer; default for .md
    # atom
    # evernote
    # java
    # kindle
    # postman
    # sketch
    # skype
    # skype-for-business

    # Fonts (homebrew/cask-fonts was merged into the main cask repo; no tap needed)
    font-hack
    font-open-sans
    # font-open-sans-condensed  # no longer in Homebrew
    font-roboto
    font-roboto-condensed
    font-zilla-slab
    font-consolas-for-powerline
    # font-consolas             # no longer in Homebrew
    font-fira-code
)

# Third-party casks Homebrew may load. Homebrew refuses casks from taps outside
# its own until they are trusted (stored in ~/.homebrew/trust.json). Trust is
# per cask, not per tap, so a tap can't slip in anything else.
trusted_casks=(
    b451c/quickmd/quickmd
)

# Casks install here instead of /Applications, which this account can't write
# to on a managed Mac.
cask_appdir="$HOME/Applications"
mkdir -p "$cask_appdir"

# Apps downloaded from their developer instead of Homebrew. Each NAME needs an
# install_NAME function (in lib.sh) and an entry in download_app_path. If NAME
# is found installed as a cask, it is detached from Homebrew (see detach_cask).
downloads=(
    bettertouchtool
)

# download_app_path NAME
# Prints where a direct-download app ends up once installed.
download_app_path() {
    case "$1" in
        bettertouchtool) echo "/Applications/BetterTouchTool.app" ;;
    esac
}

# detach_cask CASK
# Make Homebrew forget a cask without touching its app, by deleting the cask's
# Caskroom entry (a symlink to the app plus install metadata). Homebrew has no
# command for this: `brew uninstall --cask` removes the app as well.
detach_cask() {
    local entry
    entry="$(brew --caskroom)/$1"
    [ -d "$entry" ] && rm -rf "$entry"
}

# existing_app CASK
# Succeeds, printing the path, when an app this cask would install is already
# in /Applications or ~/Applications (e.g. installed by hand). Casks with no
# .app, like fonts, never match. App names come from the cask's own metadata.
existing_app() {
    local app dir
    while IFS= read -r app; do
        [ -n "$app" ] || continue
        for dir in /Applications "$cask_appdir"; do
            if [ -e "$dir/$app" ]; then
                echo "$dir/$app"
                return 0
            fi
        done
    done < <(brew info --cask --json=v2 "$1" 2>/dev/null | grep -o '"[^"/]*\.app"' | tr -d '"' | sort -u)
    return 1
}

# existing_command CASK
# Succeeds, printing the path, when a CLI cask's command is already on PATH from
# another installer (e.g. Claude Code's native installer in ~/.local/bin), so
# Homebrew doesn't install a second, conflicting copy.
existing_command() {
    local cmd
    case "$1" in
        claude-code) cmd=claude ;;
        *) return 1 ;;
    esac
    command -v "$cmd" 2>/dev/null
}

# Tap and trust third-party casks up front: until then Homebrew won't even
# read them, so the checks below couldn't tell whether they are installed.
for cask in "${trusted_casks[@]}"; do
    tap="${cask%/*}"
    if ! brew tap | grep -qx "$tap"; then
        brew tap "$tap" || echo "  failed   could not tap $tap"
    fi
    brew trust --cask "$cask" >/dev/null || echo "  failed   could not trust $cask"
done

installed_formulae="$(brew list --formula -1 2>/dev/null)"
installed_casks="$(brew list --cask -1 2>/dev/null)"

# Work out what still needs installing. Each pending package is recorded in
# three parallel arrays: its name, its kind, and whether it is selected.
pending_names=()
pending_kinds=()
menu_labels=()
menu_checked=()

add_pending() {
    pending_names+=("$1")
    pending_kinds+=("$2")
    menu_labels+=("$(printf '%-30s %s' "$1" "$2")")
    menu_checked+=(1)
}

echo "Checking what is already installed..."
for name in "${formulae[@]}"; do
    # The second check catches aliases: "python" is listed as "python@3.x".
    if grep -qx "$name" <<<"$installed_formulae" || brew list --formula "$name" >/dev/null 2>&1; then
        echo "  ok       $name"
    else
        add_pending "$name" "cli tool"
    fi
done

for name in "${casks[@]}"; do
    # brew list shows a tap's cask by its short name (b451c/quickmd/quickmd -> quickmd).
    if grep -qx "${name##*/}" <<<"$installed_casks"; then
        echo "  ok       $name"
    elif app="$(existing_app "$name")"; then
        echo "  skip     $name ($app already exists, not managed by Homebrew)"
    elif app="$(existing_command "$name")"; then
        echo "  skip     $name ($app already exists, not managed by Homebrew)"
    elif [[ "$name" == font-* ]]; then
        add_pending "$name" "font"
    else
        add_pending "$name" "app"
    fi
done

for name in "${downloads[@]}"; do
    app="$(download_app_path "$name")"
    # A copy that was installed as a cask is still replaced by `brew upgrade`,
    # which is what downloading it directly is meant to avoid.
    if grep -qx "$name" <<<"$installed_casks"; then
        if [ ! -e "$app" ]; then
            echo "  note     $name is a Homebrew cask installed somewhere other than $app;"
            echo "           run 'brew uninstall --cask $name', then re-run this script"
            continue
        elif detach_cask "$name"; then
            echo "  detached $name (Homebrew no longer manages $app)"
        else
            echo "  failed   could not detach $name from Homebrew"
        fi
    fi
    if [ -e "$app" ]; then
        echo "  ok       $name"
    else
        add_pending "$name" "app (direct download)"
    fi
done

if [ ${#pending_names[@]} -eq 0 ]; then
    echo "Nothing left to install."
    exit 0
fi

# Ask which of the pending packages to install. Without a terminal, or with
# --yes, everything pending is installed.
if [ "$assume_yes" -eq 0 ] && [ -t 0 ] && [ -t 1 ]; then
    echo
    if ! checkbox_menu "Choose what to install"; then
        echo "Cancelled; nothing installed."
        exit 0
    fi
fi

failures=()
echo
for ((i = 0; i < ${#pending_names[@]}; i++)); do
    name="${pending_names[$i]}"
    if [ "${menu_checked[$i]}" != 1 ]; then
        echo "  not selected  $name"
        continue
    fi
    echo "Installing $name..."
    case "${pending_kinds[$i]}" in
        "cli tool") brew install "$name" || failures+=("$name") ;;
        "app (direct download)") "install_$name" || failures+=("$name (download)") ;;
        *) brew install --cask --appdir="$cask_appdir" "$name" || failures+=("$name (cask)") ;;
    esac
done

if [ ${#failures[@]} -gt 0 ]; then
    echo
    echo "These packages failed to install:"
    printf '  %s\n' "${failures[@]}"
    exit 1
fi
