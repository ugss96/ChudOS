# GothAngelsOS: show the fastfetch card in every interactive bash shell.
# gothangelsos-shell (used by kitty/foot) sets GOTHANGELOSOS_FASTFETCH_SHOWN so the card is
# not printed twice when the terminal wrapper already drew it.
[[ $- == *i* ]] || return 0
if [[ -z ${GOTHANGELOSOS_FASTFETCH_SHOWN:-} ]] && command -v gothangelsos-fastfetch >/dev/null 2>&1; then
	export GOTHANGELOSOS_FASTFETCH_SHOWN=1
	gothangelsos-fastfetch 2>/dev/null || true
fi
