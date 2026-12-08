#!/bin/bash
# Launches all API services in a tmux session with panes in a single window.
# In a Rex terminal (outside tmux), uses a Rex session and tab instead.
# Usage: ./ankored-api.sh [start|stop] [--here]
#   --here  use the current tmux/Rex session (and its repo, if it has api/src)
#           instead of the dedicated ankored-app session

SESSION="ankored-app"
REX_SESSION_LABEL="~/git/ankored-app"
WINDOW="api"
API_ROOT="$HOME/git/ankored-app/api/src"
HERE=0
USE_REX=0
if [ -n "$REX_BLOCK" ] && [ -z "$TMUX" ]; then
    USE_REX=1
fi

parse_args() {
    ACTION="start"
    for arg in "$@"; do
        case "$arg" in
            --here)      HERE=1 ;;
            start|stop)  ACTION="$arg" ;;
            *)           echo "Usage: $0 [start|stop] [--here]"; exit 1 ;;
        esac
    done

    if [ "$HERE" -eq 1 ] && [ "$USE_REX" -eq 1 ]; then
        local root
        root=$(git rev-parse --show-toplevel 2>/dev/null)
        if [ -n "$root" ] && [ -d "$root/api/src" ]; then
            API_ROOT="$root/api/src"
        fi
    elif [ "$HERE" -eq 1 ]; then
        if [ -z "$TMUX" ]; then
            echo "--here requires being inside a tmux session"
            exit 1
        fi
        SESSION="$(tmux display-message -p '#S')"

        # Use this session's repo if it looks like the monorepo
        local root
        root=$(git -C "$(tmux display-message -p '#{session_path}')" rev-parse --show-toplevel 2>/dev/null)
        if [ -n "$root" ] && [ -d "$root/api/src" ]; then
            API_ROOT="$root/api/src"
        fi
    fi
}

stop_session() {
    if ! tmux has-session -t "$SESSION" 2>/dev/null; then
        echo "No $SESSION session running"
        return
    fi

    if tmux list-windows -t "$SESSION" -F '#W' 2>/dev/null | grep -q "^${WINDOW}$"; then
        tmux kill-window -t "$SESSION:$WINDOW"
        echo "Stopped $WINDOW"
    else
        echo "No $WINDOW window in $SESSION"
    fi
}

start_session() {
    local target="$SESSION:$WINDOW"

    # Create session if it doesn't exist
    if ! tmux has-session -t "$SESSION" 2>/dev/null; then
        tmux new-session -d -s "$SESSION" -n "$WINDOW"
    elif tmux list-windows -t "$SESSION" -F '#W' 2>/dev/null | grep -q "^${WINDOW}$"; then
        echo "$WINDOW window already exists"
        if [ -n "$TMUX" ]; then
            tmux switch-client -t "$target"
        else
            tmux attach -t "$target"
        fi
        return
    elif [ "$HERE" -eq 0 ] && [ -n "$TMUX" ] && [ "$(tmux display-message -p '#S')" = "$SESSION" ]; then
        # Already in the ankored-app session — reuse the current window
        tmux rename-window "$WINDOW"
    else
        # --here (or an unattached session): add a window, leave existing ones alone
        tmux new-window -t "$SESSION" -n "$WINDOW"
    fi

    # Top-left: IdentityServer (initial pane)
    tmux send-keys -t "$target" \
        "cd '$API_ROOT/AnkoredApi.IdentityServer' && ASPNETCORE_ENVIRONMENT=Development ASPNETCORE_URLS=https://localhost:44383 dotnet run" Enter

    # Top-right: HttpApiHost (split right, new pane is active)
    tmux split-window -h -t "$target"
    tmux send-keys -t "$target" \
        "cd '$API_ROOT/AnkoredApi.HttpApi.Host' && ASPNETCORE_ENVIRONMENT=Development ASPNETCORE_URLS=https://localhost:44332 DOTNET_WATCH_RESTART_ON_RUDE_EDIT=true dotnet watch run" Enter

    # Bottom-left: BackgroundJobs (go back to left pane, split down)
    tmux select-pane -t "$target" -L
    tmux split-window -v -t "$target"
    tmux send-keys -t "$target" \
        "cd '$API_ROOT/AnkoredApi.BackgroundJobRunner' && DOTNET_ENVIRONMENT=Development DOTNET_WATCH_RESTART_ON_RUDE_EDIT=true dotnet watch run" Enter

    # Bottom-right: Azurite (go to top-right pane, split down)
    tmux select-pane -t "$target" -U
    tmux select-pane -t "$target" -R
    tmux split-window -v -t "$target"
    tmux send-keys -t "$target" \
        "azurite --location $HOME/.AzureToolsForIntelliJ/azurite --loose --skipApiVersionCheck --cert $HOME/certs/localhost+1.pem --key $HOME/certs/localhost+1-key.pem" Enter

    # Focus back on top-left
    tmux select-pane -t "$target" -U
    tmux select-pane -t "$target" -L

    if [ -n "$TMUX" ]; then
        tmux switch-client -t "$target"
    else
        tmux attach -t "$target"
    fi
}

rex_target_session() {
    if [ "$HERE" -eq 1 ]; then
        rex whoami --json | jq -r '.session_id'
    else
        rex ls --json | jq -r --arg label "$REX_SESSION_LABEL" \
            'first(.sessions[] | select(.label == $label) | .session_id) // empty'
    fi
}

rex_api_window() {
    rex window ls -s "$1" --json | jq -r --arg label "$WINDOW" \
        'first(.windows[] | select(.label == $label) | .window_id) // empty'
}

rex_show() {
    if ! rex do session.select session_id="$1" window_id="$2" >/dev/null 2>&1; then
        echo "Switch to the $WINDOW tab in Rex session $(rex ls --json | jq -r --arg id "$1" '.sessions[] | select(.session_id == $id) | .label')"
    fi
}

rex_type() {
    if [ -z "$2" ]; then
        echo "Missing Rex pane; not sending: $3" >&2
        exit 1
    fi
    rex send -s "$1" -b "$2" "$3" && rex send-key -s "$1" -b "$2" enter
}

rex_split() {
    rex split -s "$1" -b "$2" --split="$3" -c "$4" --focus=false --json | jq -r '.block_ids[0] // empty'
}

rex_stop() {
    local session window
    session=$(rex_target_session)
    if [ -z "$session" ]; then
        echo "No $REX_SESSION_LABEL session running"
        return
    fi

    window=$(rex_api_window "$session")
    if [ -z "$window" ]; then
        echo "No $WINDOW tab in this session"
        return
    fi

    rex window close -s "$session" "$window"
    echo "Stopped $WINDOW"
}

rex_start() {
    local session window created top_left top_right bottom_left bottom_right
    session=$(rex_target_session)

    if [ -z "$session" ]; then
        created=$(rex new "$REX_SESSION_LABEL" --window "$WINDOW" -c "$API_ROOT/AnkoredApi.IdentityServer" --json) || exit 1
        session=$(jq -r '.session_id' <<<"$created")
        window=$(jq -r '.initial_windows[0].window_id' <<<"$created")
        top_left=$(jq -r '.initial_windows[0].block_ids[0]' <<<"$created")
    else
        window=$(rex_api_window "$session")
        if [ -n "$window" ]; then
            echo "$WINDOW tab already exists"
            rex_show "$session" "$window"
            return
        fi
        created=$(rex window new -s "$session" "$WINDOW" -c "$API_ROOT/AnkoredApi.IdentityServer" --json) || exit 1
        window=$(jq -r '.window_id' <<<"$created")
        top_left=$(jq -r '.block_ids[0]' <<<"$created")
    fi

    rex_type "$session" "$top_left" \
        "ASPNETCORE_ENVIRONMENT=Development ASPNETCORE_URLS=https://localhost:44383 dotnet run"

    top_right=$(rex_split "$session" "$top_left" right "$API_ROOT/AnkoredApi.HttpApi.Host")
    rex_type "$session" "$top_right" \
        "ASPNETCORE_ENVIRONMENT=Development ASPNETCORE_URLS=https://localhost:44332 DOTNET_WATCH_RESTART_ON_RUDE_EDIT=true dotnet watch run"

    bottom_left=$(rex_split "$session" "$top_left" below "$API_ROOT/AnkoredApi.BackgroundJobRunner")
    rex_type "$session" "$bottom_left" \
        "DOTNET_ENVIRONMENT=Development DOTNET_WATCH_RESTART_ON_RUDE_EDIT=true dotnet watch run"

    bottom_right=$(rex_split "$session" "$top_right" below "$API_ROOT")
    rex_type "$session" "$bottom_right" \
        "azurite --location $HOME/.AzureToolsForIntelliJ/azurite --loose --skipApiVersionCheck --cert $HOME/certs/localhost+1.pem --key $HOME/certs/localhost+1-key.pem"

    rex focus -s "$session" "$top_left" >/dev/null
    rex_show "$session" "$window"
}

parse_args "$@"

case "$USE_REX:$ACTION" in
    1:stop)  rex_stop ;;
    1:start) rex_start ;;
    0:stop)  stop_session ;;
    0:start) start_session ;;
esac
