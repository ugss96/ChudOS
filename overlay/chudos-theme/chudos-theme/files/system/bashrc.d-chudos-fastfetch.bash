# ChudOS: show the fastfetch card in every interactive bash shell.
# Shell wrappers/rc files may set CHUDOS_FASTFETCH_SHOWN (or legacy
# WEBOS_FASTFETCH_SHOWN) so the card is not printed twice.
[[ $- == *i* ]] || return 0
if [[ -z ${CHUDOS_FASTFETCH_SHOWN:-}${WEBOS_FASTFETCH_SHOWN:-} ]] && command -v chudos-fastfetch >/dev/null 2>&1; then
	export CHUDOS_FASTFETCH_SHOWN=1
	export WEBOS_FASTFETCH_SHOWN=1
	chudos-fastfetch 2>/dev/null || true
fi
