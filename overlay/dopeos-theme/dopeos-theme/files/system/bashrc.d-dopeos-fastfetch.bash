# DopeOS: show the fastfetch card in every interactive bash shell.
# Shell wrappers/rc files may set DOPEOS_FASTFETCH_SHOWN so the card is not
# printed twice.
[[ $- == *i* ]] || return 0
if [[ -z ${DOPEOS_FASTFETCH_SHOWN:-} ]] && command -v dopeos-fastfetch >/dev/null 2>&1; then
	export DOPEOS_FASTFETCH_SHOWN=1
	dopeos-fastfetch 2>/dev/null || true
fi
