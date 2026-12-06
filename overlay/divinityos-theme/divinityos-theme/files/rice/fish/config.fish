# DivinityOS fish — minimal monochrome prompt.
if status is-interactive
    set -g fish_greeting
    if test -z "$DIVINITYOS_FASTFETCH_SHOWN"
        set -gx DIVINITYOS_FASTFETCH_SHOWN 1
        if command -q divinityos-fastfetch
            divinityos-fastfetch
        else if command -q fastfetch
            fastfetch
        end
    end
end
