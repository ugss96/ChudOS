EAPI=8

inherit toolchain-funcs

DESCRIPTION="GothAngelsOS rice — the black/transparent Hyprland theme, dotfiles and session glue"
HOMEPAGE="https://github.com/ugss96/GothAngelsOS/"
SRC_URI=""

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
IUSE=""

# Only what the rice itself needs at runtime. The desktop stack proper is
# pulled in by gothangelsos-desktop/gothangelsos-desktop.
RDEPEND="
	app-misc/brightnessctl
	app-misc/jq
	dev-python/pycairo
	dev-python/pillow
	gui-apps/grim
	gui-apps/slurp
	gui-apps/wdisplays
	gui-apps/swaybg
	gui-apps/waypaper
	gui-apps/wl-clipboard
	gui-libs/gtk-layer-shell[introspection]
	media-fonts/inter
	media-fonts/jetbrains-mono
	media-fonts/nerdfonts
	media-gfx/chafa
	media-sound/playerctl
	x11-libs/libnotify
	|| (
		gnome-base/librsvg
		media-gfx/imagemagick
	)
"

# Files that another package owns are NOT installed from this package's image;
# they are written (with a one-time backup) by `gothangelsos-rice --system` in
# pkg_postinst. That keeps the tree free of file collisions with gtk+,
# gui-apps/sddm, gui-wm/hyprland and friends.

S="${WORKDIR}"

src_install() {
	# --- 1. the rice, kept pristine under /usr/share/gothangelsos/rice ----------
	insinto /usr/share/gothangelsos/rice
	doins -r "${FILESDIR}"/rice/. || die "failed to install rice"

	# --- 1b. selectable dotfiles profiles -------------------------------
	insinto /usr/share/gothangelsos/dotfiles
	doins -r "${FILESDIR}"/dotfiles/. || die "failed to install dotfiles profiles"

	# --- 2. branding assets ---------------------------------------------
	insinto /usr/share/gothangelsos
	# The logo, not the wallpaper: gothangelsos-wallpaper.svg is a 3840x2160 black
	# rectangle, so using it here made hyprlock and the KDE About page draw an
	# invisible black square. gothangelsos-logo.svg is the real 512x512 mark.
	newins "${FILESDIR}"/rice/wallpapers/gothangelsos-logo.svg logo.svg
	if [[ -f "${FILESDIR}"/system/gothangelsos-logo.png ]]; then
		newins "${FILESDIR}"/system/gothangelsos-logo.png gothangelsos-logo.png
	fi
	insinto /usr/share/gothangelsos/wallpaper
	if [[ -f "${FILESDIR}"/rice/wallpapers/gothangelsos-wallpaper.png ]]; then
		newins "${FILESDIR}"/rice/wallpapers/gothangelsos-wallpaper.png gothangelsos-wallpaper.png
		if [[ -f "${FILESDIR}"/rice/wallpapers/gothangelsos-wallpaper-dark.png ]]; then
			newins "${FILESDIR}"/rice/wallpapers/gothangelsos-wallpaper-dark.png gothangelsos-wallpaper-dark.png
		else
			newins "${FILESDIR}"/rice/wallpapers/gothangelsos-wallpaper.png gothangelsos-wallpaper-dark.png
		fi
	fi

	# --- 2b. system-wide fallbacks (work even before the user rice) ------
	insinto /etc/xdg/kitty
	newins "${FILESDIR}"/rice/kitty/kitty.conf kitty.conf
	insinto /etc/xdg/waybar
	newins "${FILESDIR}"/rice/waybar/config.jsonc config.jsonc
	newins "${FILESDIR}"/rice/waybar/style.css style.css
	insinto /etc/sddm.conf.d
	newins "${FILESDIR}"/system/sddm-gothangelsos.conf 10-gothangelsos.conf
	newins "${FILESDIR}"/system/sddm-gothangelsos-lock.conf 30-gothangelsos-lock.conf

	# SDDM greeter styled like the GothAngelsOS hyprlock screen.
	insinto /usr/share/sddm/themes/gothangelsos-lock
	doins "${FILESDIR}"/sddm/gothangelsos-lock/theme.conf
	doins "${FILESDIR}"/sddm/gothangelsos-lock/metadata.desktop
	doins "${FILESDIR}"/sddm/gothangelsos-lock/Main.qml
	doins "${FILESDIR}"/sddm/gothangelsos-lock/arrow.svg

	# --- 3. session environment -----------------------------------------
	insinto /etc/profile.d
	newins "${FILESDIR}"/system/profile.d-gothangelsos.sh gothangelsos.sh
	insinto /etc/environment.d
	newins "${FILESDIR}"/system/environment.d-gothangelsos.conf 10-gothangelsos.conf
	insinto /etc
	newins "${FILESDIR}"/system/locale.conf locale.conf
	insinto /etc/xdg
	newins "${FILESDIR}"/system/xdg/kcm-about-distrorc kcm-about-distrorc
	insinto /usr/local/share/applications
	newins "${FILESDIR}"/system/desktop-overrides/discord.desktop discord.desktop
	newins "${FILESDIR}"/system/desktop-overrides/kdesystemsettings.desktop kdesystemsettings.desktop
	newins "${FILESDIR}"/system/desktop-overrides/systemsettings.desktop systemsettings.desktop
	insinto /usr/share/icons/default
	newins "${FILESDIR}"/system/icons-default/index.theme index.theme

	# xdg-desktop-portal defaults (Hyprland session). Install to /etc so we
	# do not collide with portals.conf / hyprland-portals.conf owned by the
	# xdg-desktop-portal and hyprland packages.
	insinto /etc/xdg-desktop-portal
	if compgen -G "${FILESDIR}"/system/xdg-desktop-portal/*.conf > /dev/null; then
		doins "${FILESDIR}"/system/xdg-desktop-portal/*.conf
	fi

	# --- 4. Wayland session entries --------------------------------------
	# Named `gothangelsos`, not `hyprland`, so we never collide with the upstream
	# package's own desktop file. Only Wayland entries are installed: Hyprland
	# cannot run under X11, and a duplicate xsessions/gothangelsos.desktop made SDDM
	# show the same session twice. The mono rice is the only GothAngelsOS look.
	insinto /usr/share/wayland-sessions
	newins "${FILESDIR}"/system/gothangelsos.desktop gothangelsos.desktop
	newins "${FILESDIR}"/system/gothangelsos-gamescope.desktop gothangelsos-gamescope.desktop

	# --- 4b. application entries ----------------------------------------
	insinto /usr/share/applications
	newins "${FILESDIR}"/system/gothangelsos-settings.desktop gothangelsos-settings.desktop

	# --- 5. OpenRC: first-boot glue -------------------------------------
	exeinto /etc/local.d
	newexe "${FILESDIR}"/system/local.d-gothangelsos.start gothangelsos.start

	# --- 5b. per-login glue ---------------------------------------------
	insinto /etc/xdg/autostart
	newins "${FILESDIR}"/system/gothangelsos-rice-autostart.desktop gothangelsos-rice.desktop
	newins "${FILESDIR}"/system/gothangelsos-plasma-setup.desktop gothangelsos-plasma-setup.desktop

	# Show the fastfetch card in interactive bash/zsh/fish shells that were
	# not started through gothangelsos-shell (TTYs, ssh, other terminals). The
	# GOTHANGELOSOS_FASTFETCH_SHOWN guard keeps it from printing twice.
	insinto /etc/bash/bashrc.d
	newins "${FILESDIR}"/system/bashrc.d-gothangelsos-fastfetch.bash 00-gothangelsos-fastfetch.bash
	insinto /etc/zsh
	newins "${FILESDIR}"/system/zshrc-gothangelsos-fastfetch zshrc
	insinto /etc/fish/conf.d
	newins "${FILESDIR}"/system/fish-conf-gothangelsos.fish 00-gothangelsos-fastfetch.fish

	# --- 6. helper binaries ---------------------------------------------
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/gothangelsos-rice gothangelsos-rice
	newexe "${FILESDIR}"/system/gothangelsos-session gothangelsos-session
	newexe "${FILESDIR}"/system/gothangelsos-portals gothangelsos-portals
	newexe "${FILESDIR}"/system/gothangelsos-autostart gothangelsos-autostart
	newexe "${FILESDIR}"/system/gothangelsos-dotfiles gothangelsos-dotfiles
	newexe "${FILESDIR}"/system/gothangelsos-wallpaper gothangelsos-wallpaper
	newexe "${FILESDIR}"/system/gothangelsos-accent gothangelsos-accent

	# Shareable colourways: `gothangelsos-accent --apply /usr/share/gothangelsos/colourways/gothangelsos-crimson.json`
	insinto /usr/share/gothangelsos/colourways
	doins "${FILESDIR}"/colourways/gothangelsos-crimson.json

	# Seed waypaper with the GothAngelsOS wallpaper folder + hyprpaper backend
	insinto /etc/skel/.config/waypaper
	newins "${FILESDIR}"/system/waypaper-config.ini config.ini
	newexe "${FILESDIR}"/system/gothangelsos-shot gothangelsos-shot
	newexe "${FILESDIR}"/system/gothangelsos-gaming gothangelsos-gaming
	newexe "${FILESDIR}"/system/gothangelsos-shell gothangelsos-shell
	newexe "${FILESDIR}"/system/gothangelsos-fastfetch gothangelsos-fastfetch
	newexe "${FILESDIR}"/system/gothangelsos-update gothangelsos-update
	newexe "${FILESDIR}"/system/gothangelsos-plasma-setup gothangelsos-plasma-setup
	newexe "${FILESDIR}"/system/gothangelsos-settings gothangelsos-settings
	newexe "${FILESDIR}"/system/gothangelsos-menu gothangelsos-menu
	newexe "${FILESDIR}"/system/gothangelsos-actions gothangelsos-actions
	newexe "${FILESDIR}"/system/gothangelsos-bar-settings gothangelsos-bar-settings
	newexe "${FILESDIR}"/system/gothangelsos-cheatsheet gothangelsos-cheatsheet
	newexe "${FILESDIR}"/system/gothangelsos-chafa-logo gothangelsos-chafa-logo
	newexe "${FILESDIR}"/system/gothangelsos-music gothangelsos-music
	newexe "${FILESDIR}"/system/gothangelsos-mpris gothangelsos-mpris
	newexe "${FILESDIR}"/system/gothangelsos-workspace-scroll gothangelsos-workspace-scroll
	# Waybar IPC shim: rewrites legacy workspace dispatches for Hyprland 0.57.
	insinto /usr/lib/gothangelsos
	newins "${FILESDIR}"/system/waybar-ipc-shim.c waybar-ipc-shim.c
	$(tc-getCC) -shared -fPIC -o "${D}"/usr/lib/gothangelsos/waybar-ipc-shim.so \
		"${D}"/usr/lib/gothangelsos/waybar-ipc-shim.c -ldl || die "failed to build waybar IPC shim"
	rm -f "${D}"/usr/lib/gothangelsos/waybar-ipc-shim.c
	# Wrap waybar so every launch keeps the IPC shim loaded (workspace clicks).
	exeinto /usr/local/bin
	newexe "${FILESDIR}"/system/waybar-wrapper waybar
	newexe "${FILESDIR}"/system/discord-launcher discord
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/gothangelsos-refresh gothangelsos-refresh
	newexe "${FILESDIR}"/system/gothangelsos-discord-theme gothangelsos-discord-theme
	newexe "${FILESDIR}"/system/gothangelsos-spotify-transparency gothangelsos-spotify-transparency
	newexe "${FILESDIR}"/system/gothangelsos-stats gothangelsos-stats
	newexe "${FILESDIR}"/system/gothangelsos-update-indicator gothangelsos-update-indicator

	# GothAngelsOS browser/player theming (Firefox chrome + Spicetify user.css)
	insinto /usr/share/gothangelsos/rice/firefox
	doins "${FILESDIR}"/rice/firefox/userChrome.css
	doins "${FILESDIR}"/rice/firefox/userContent.css
	doins "${FILESDIR}"/rice/firefox/user.js
	insinto /usr/share/gothangelsos/rice/spotify
	doins "${FILESDIR}"/rice/spotify/spotify
	insinto /usr/share/gothangelsos/rice/applications
	doins "${FILESDIR}"/rice/applications/com.github.wwmm.easyeffects.desktop
	insinto /usr/share/gothangelsos/rice/spicetify
	doins "${FILESDIR}"/rice/spicetify/user.css

	# --- 7. docs ---------------------------------------------------------
	dodoc "${FILESDIR}"/rice/README.rice
	insinto /usr/share/gothangelsos
	newins "${FILESDIR}"/GOTHANGELOSOS-INFO.txt GOTHANGELOSOS-INFO.txt
}

pkg_postinst() {
	elog "GothAngelsOS rice installed under /usr/share/gothangelsos/rice."
	elog ""

	if [[ -x ${EROOT}/usr/bin/gothangelsos-wallpaper ]]; then
		${EROOT}/usr/bin/gothangelsos-wallpaper || ewarn "wallpaper generation failed (is rsvg-convert or magick installed?)"
	fi

	if [[ -x ${EROOT}/usr/bin/gothangelsos-rice ]]; then
		${EROOT}/usr/bin/gothangelsos-rice --system || ewarn "gothangelsos-rice --system reported a problem"
	fi

	elog "Re-apply the rice for your own user at any time:"
	elog "  gothangelsos-rice --user"
	elog ""
	elog "Check whether the compositor picked everything up:"
	elog "  gothangelsos-rice --doctor"
}

pkg_config() {
	# `emerge --config gothangelsos-theme/gothangelsos-theme` re-applies everything
	# idempotently, including for every account in /home.
	einfo "Re-applying the GothAngelsOS rice"
	${EROOT}/usr/bin/gothangelsos-rice --system --force || die "gothangelsos-rice failed"
}
