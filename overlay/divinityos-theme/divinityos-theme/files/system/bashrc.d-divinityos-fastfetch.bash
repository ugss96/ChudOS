# DivinityOS: show the fastfetch card in every interactive bash shell.
# divinityos-shell (used by kitty/foot) sets DIVINITYOS_FASTFETCH_SHOWN so the card is
# not printed twice when the terminal wrapper already drew it.
[[ $- == *i* ]] || return 0
if [[ -z ${DIVINITYOS_FASTFETCH_SHOWN:-} ]] && command -v divinityos-fastfetch >/dev/null 2>&1; then
	export DIVINITYOS_FASTFETCH_SHOWN=1
	divinityos-fastfetch 2>/dev/null || true
fi
