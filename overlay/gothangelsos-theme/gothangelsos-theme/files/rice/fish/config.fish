# GothAngelsOS fish — minimal monochrome prompt.
if status is-interactive
    set -g fish_greeting
    if test -z "$GOTHANGELOSOS_FASTFETCH_SHOWN"
        set -gx GOTHANGELOSOS_FASTFETCH_SHOWN 1
        if command -q gothangelsos-fastfetch
            gothangelsos-fastfetch
        else if command -q fastfetch
            fastfetch
        end
    end
end
