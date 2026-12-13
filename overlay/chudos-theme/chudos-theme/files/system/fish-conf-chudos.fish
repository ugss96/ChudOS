# ChudOS: show the fastfetch card in every interactive fish shell.
# Shell wrappers/rc files may set CHUDOS_FASTFETCH_SHOWN so the card is not
# printed twice.
if status is-interactive
    if test -z "$CHUDOS_FASTFETCH_SHOWN"; and command -q chudos-fastfetch
        set -gx CHUDOS_FASTFETCH_SHOWN 1
        chudos-fastfetch 2>/dev/null; or true
    end
end
