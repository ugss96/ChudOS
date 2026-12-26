# DopeOS fish — minimal monochrome prompt.
if status is-interactive
    set -g fish_greeting
    if test -z "$DOPEOS_FASTFETCH_SHOWN"
        set -gx DOPEOS_FASTFETCH_SHOWN 1
        if command -q dopeos-fastfetch
            dopeos-fastfetch
        else if command -q fastfetch
            fastfetch
        end
    end
end
