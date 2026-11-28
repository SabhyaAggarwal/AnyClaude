#!/usr/bin/env fish

# Runs when the user presses Ctrl+C at any question
function cancelled
    echo
    echo "Cancelled. Nothing was changed."
    exit 130
end

# Question 1: where should the settings apply?
echo "Where should these settings apply?"
echo "  1) Everywhere (global)"
echo "  2) Only this folder"
echo "  3) Only this terminal session"

while true
    read -n 1 -P "Choose 1, 2 or 3: " scope_choice
    or cancelled
    echo
    switch $scope_choice
        case 1
            set scope global
            break
        case 2
            set scope project
            break
        case 3
            set scope session
            break
        case '*'
            echo "That's not an option, please try again."
    end
end
echo

# Question 2: which provider?
echo "Where should Claude Code connect?"
echo "  1) OpenRouter"
echo "  2) Anthropic Messages compatible base URL"

while true
    read -n 1 -P "Choose 1 or 2: " choice
    or cancelled
    echo
    switch $choice
        case 1
            set provider openrouter
            set base_url "https://openrouter.ai/api"
            break
        case 2
            set provider custom
            break
        case '*'
            echo "That's not an option, please try again."
    end
end

# Question 3: base URL (only for the custom option)
if test "$provider" = custom
    while true
        read -P "Base URL: " base_url
        or cancelled
        if string match -q 'http*' -- $base_url
            break
        end
        echo "Please enter a URL starting with http:// or https://"
    end
end

# Question 4: API key (hidden while typing)
while true
    read -s -P "API key: " api_key
    or cancelled
    echo
    if test -n "$api_key"
        break
    end
    echo "Please enter your API key."
end

# Question 5: model ID
while true
    read -P "Model ID: " model
    or cancelled
    if test -n "$model"
        break
    end
    echo "Please enter a model ID."
end

# Apply the settings
switch $scope
    case session
        set -gx ANTHROPIC_BASE_URL $base_url
        set -gx ANTHROPIC_AUTH_TOKEN $api_key
        set -gx ANTHROPIC_API_KEY ""
        set -gx ANTHROPIC_MODEL $model
        echo "Starting a new shell connected to $base_url"
        echo "Run claude here. Type exit to go back to normal."
        exec $SHELL
    case global
        set settings ~/.claude/settings.json
    case project
        set settings .claude/settings.local.json
end

mkdir -p (dirname $settings)

# Create an empty settings file if there isn't one
if not test -f $settings
    echo '{}' >$settings
end

# Back up the current settings
cp $settings $settings.bak

# Write the new values
set tmp (mktemp)
if jq --arg url "$base_url" --arg key "$api_key" --arg model "$model" '
    .env = (.env // {}) + {
        ANTHROPIC_BASE_URL: $url,
        ANTHROPIC_AUTH_TOKEN: $key,
        ANTHROPIC_API_KEY: "",
        ANTHROPIC_MODEL: $model
    }
' $settings >$tmp
    mv $tmp $settings
    chmod 600 $settings $settings.bak
    echo "Done! Claude Code now connects to $base_url"
    echo "If you were logged in to Anthropic before, run /logout inside Claude Code once."
else
    rm -f $tmp
    echo "Couldn't update $settings. Your original is untouched."
    exit 1
end
