# GothAngelsOS: show the fastfetch card in every interactive fish shell.
# gothangelsos-shell (used by kitty/foot) sets GOTHANGELOSOS_FASTFETCH_SHOWN so the card is
# not printed twice when the terminal wrapper already drew it.
if status is-interactive
    if test -z "$GOTHANGELOSOS_FASTFETCH_SHOWN"; and command -q gothangelsos-fastfetch
        set -gx GOTHANGELOSOS_FASTFETCH_SHOWN 1
        gothangelsos-fastfetch 2>/dev/null; or true
    end
end
