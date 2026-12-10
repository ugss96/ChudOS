# ChudOS fish — minimal monochrome prompt.
if status is-interactive
    set -g fish_greeting
    if test -z "$CHUDOS_FASTFETCH_SHOWN"
        set -gx CHUDOS_FASTFETCH_SHOWN 1
        if command -q chudos-fastfetch
            chudos-fastfetch
        else if command -q fastfetch
            fastfetch
        end
    end
end
