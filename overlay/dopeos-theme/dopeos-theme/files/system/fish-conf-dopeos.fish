# DopeOS: show the fastfetch card in every interactive fish shell.
# Shell wrappers/rc files may set DOPEOS_FASTFETCH_SHOWN so the card is not
# printed twice.
if status is-interactive
    if test -z "$DOPEOS_FASTFETCH_SHOWN"; and command -q dopeos-fastfetch
        set -gx DOPEOS_FASTFETCH_SHOWN 1
        dopeos-fastfetch 2>/dev/null; or true
    end
end
