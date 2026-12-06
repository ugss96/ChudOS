# DivinityOS: show the fastfetch card in every interactive fish shell.
# divinityos-shell (used by kitty/foot) sets DIVINITYOS_FASTFETCH_SHOWN so the card is
# not printed twice when the terminal wrapper already drew it.
if status is-interactive
    if test -z "$DIVINITYOS_FASTFETCH_SHOWN"; and command -q divinityos-fastfetch
        set -gx DIVINITYOS_FASTFETCH_SHOWN 1
        divinityos-fastfetch 2>/dev/null; or true
    end
end
