# ChudOS: show the fastfetch card in every interactive bash shell.
# chudos-shell (used by kitty/foot) sets CHUDOS_FASTFETCH_SHOWN so the card is
# not printed twice when the terminal wrapper already drew it.
[[ $- == *i* ]] || return 0
if [[ -z ${CHUDOS_FASTFETCH_SHOWN:-} ]] && command -v chudos-fastfetch >/dev/null 2>&1; then
	export CHUDOS_FASTFETCH_SHOWN=1
	chudos-fastfetch 2>/dev/null || true
fi
