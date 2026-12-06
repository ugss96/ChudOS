EAPI=8

inherit toolchain-funcs

DESCRIPTION="DivinityOS rice — the black/transparent Hyprland theme, dotfiles and session glue"
HOMEPAGE="https://github.com/ugss96/DivinityOS/"
SRC_URI=""

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
IUSE=""

# Only what the rice itself needs at runtime. The desktop stack proper is
# pulled in by divinityos-desktop/divinityos-desktop.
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
# they are written (with a one-time backup) by `divinityos-rice --system` in
# pkg_postinst. That keeps the tree free of file collisions with gtk+,
# gui-apps/sddm, gui-wm/hyprland and friends.

S="${WORKDIR}"

src_install() {
	# --- 1. the rice, kept pristine under /usr/share/divinityos/rice ----------
	insinto /usr/share/divinityos/rice
	doins -r "${FILESDIR}"/rice/. || die "failed to install rice"

	# --- 1b. selectable dotfiles profiles -------------------------------
	insinto /usr/share/divinityos/dotfiles
	doins -r "${FILESDIR}"/dotfiles/. || die "failed to install dotfiles profiles"

	# --- 2. branding assets ---------------------------------------------
	insinto /usr/share/divinityos
	# The logo, not the wallpaper: divinityos-wallpaper.svg is a 3840x2160 black
	# rectangle, so using it here made hyprlock and the KDE About page draw an
	# invisible black square. divinityos-logo.svg is the real 512x512 mark.
	newins "${FILESDIR}"/rice/wallpapers/divinityos-logo.svg logo.svg
	if [[ -f "${FILESDIR}"/system/divinityos-logo.png ]]; then
		newins "${FILESDIR}"/system/divinityos-logo.png divinityos-logo.png
	fi
	insinto /usr/share/divinityos/wallpaper
	if [[ -f "${FILESDIR}"/rice/wallpapers/divinityos-wallpaper.png ]]; then
		newins "${FILESDIR}"/rice/wallpapers/divinityos-wallpaper.png divinityos-wallpaper.png
		if [[ -f "${FILESDIR}"/rice/wallpapers/divinityos-wallpaper-dark.png ]]; then
			newins "${FILESDIR}"/rice/wallpapers/divinityos-wallpaper-dark.png divinityos-wallpaper-dark.png
		else
			newins "${FILESDIR}"/rice/wallpapers/divinityos-wallpaper.png divinityos-wallpaper-dark.png
		fi
	fi

	# --- 2b. system-wide fallbacks (work even before the user rice) ------
	insinto /etc/xdg/kitty
	newins "${FILESDIR}"/rice/kitty/kitty.conf kitty.conf
	insinto /etc/xdg/waybar
	newins "${FILESDIR}"/rice/waybar/config.jsonc config.jsonc
	newins "${FILESDIR}"/rice/waybar/style.css style.css
	insinto /etc/sddm.conf.d
	newins "${FILESDIR}"/system/sddm-divinityos.conf 10-divinityos.conf
	newins "${FILESDIR}"/system/sddm-divinityos-lock.conf 30-divinityos-lock.conf

	# SDDM greeter styled like the DivinityOS hyprlock screen.
	insinto /usr/share/sddm/themes/divinityos-lock
	doins "${FILESDIR}"/sddm/divinityos-lock/theme.conf
	doins "${FILESDIR}"/sddm/divinityos-lock/metadata.desktop
	doins "${FILESDIR}"/sddm/divinityos-lock/Main.qml
	doins "${FILESDIR}"/sddm/divinityos-lock/arrow.svg

	# --- 3. session environment -----------------------------------------
	insinto /etc/profile.d
	newins "${FILESDIR}"/system/profile.d-divinityos.sh divinityos.sh
	insinto /etc/environment.d
	newins "${FILESDIR}"/system/environment.d-divinityos.conf 10-divinityos.conf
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
	# Named `divinityos`, not `hyprland`, so we never collide with the upstream
	# package's own desktop file. Only Wayland entries are installed: Hyprland
	# cannot run under X11, and a duplicate xsessions/divinityos.desktop made SDDM
	# show the same session twice. The mono rice is the only DivinityOS look.
	insinto /usr/share/wayland-sessions
	newins "${FILESDIR}"/system/divinityos.desktop divinityos.desktop
	newins "${FILESDIR}"/system/divinityos-gamescope.desktop divinityos-gamescope.desktop

	# --- 4b. application entries ----------------------------------------
	insinto /usr/share/applications
	newins "${FILESDIR}"/system/divinityos-settings.desktop divinityos-settings.desktop

	# --- 5. OpenRC: first-boot glue -------------------------------------
	exeinto /etc/local.d
	newexe "${FILESDIR}"/system/local.d-divinityos.start divinityos.start

	# --- 5b. per-login glue ---------------------------------------------
	insinto /etc/xdg/autostart
	newins "${FILESDIR}"/system/divinityos-rice-autostart.desktop divinityos-rice.desktop
	newins "${FILESDIR}"/system/divinityos-plasma-setup.desktop divinityos-plasma-setup.desktop

	# Show the fastfetch card in interactive bash/zsh/fish shells that were
	# not started through divinityos-shell (TTYs, ssh, other terminals). The
	# DIVINITYOS_FASTFETCH_SHOWN guard keeps it from printing twice.
	insinto /etc/bash/bashrc.d
	newins "${FILESDIR}"/system/bashrc.d-divinityos-fastfetch.bash 00-divinityos-fastfetch.bash
	insinto /etc/zsh
	newins "${FILESDIR}"/system/zshrc-divinityos-fastfetch zshrc
	insinto /etc/fish/conf.d
	newins "${FILESDIR}"/system/fish-conf-divinityos.fish 00-divinityos-fastfetch.fish

	# --- 6. helper binaries ---------------------------------------------
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/divinityos-rice divinityos-rice
	newexe "${FILESDIR}"/system/divinityos-session divinityos-session
	newexe "${FILESDIR}"/system/divinityos-portals divinityos-portals
	newexe "${FILESDIR}"/system/divinityos-autostart divinityos-autostart
	newexe "${FILESDIR}"/system/divinityos-dotfiles divinityos-dotfiles
	newexe "${FILESDIR}"/system/divinityos-wallpaper divinityos-wallpaper
	newexe "${FILESDIR}"/system/divinityos-accent divinityos-accent

	# Shareable colourways: `divinityos-accent --apply /usr/share/divinityos/colourways/divinityos-crimson.json`
	insinto /usr/share/divinityos/colourways
	doins "${FILESDIR}"/colourways/divinityos-crimson.json

	# Seed waypaper with the DivinityOS wallpaper folder + hyprpaper backend
	insinto /etc/skel/.config/waypaper
	newins "${FILESDIR}"/system/waypaper-config.ini config.ini
	newexe "${FILESDIR}"/system/divinityos-shot divinityos-shot
	newexe "${FILESDIR}"/system/divinityos-gaming divinityos-gaming
	newexe "${FILESDIR}"/system/divinityos-shell divinityos-shell
	newexe "${FILESDIR}"/system/divinityos-fastfetch divinityos-fastfetch
	newexe "${FILESDIR}"/system/divinityos-update divinityos-update
	newexe "${FILESDIR}"/system/divinityos-plasma-setup divinityos-plasma-setup
	newexe "${FILESDIR}"/system/divinityos-settings divinityos-settings
	newexe "${FILESDIR}"/system/divinityos-menu divinityos-menu
	newexe "${FILESDIR}"/system/divinityos-actions divinityos-actions
	newexe "${FILESDIR}"/system/divinityos-bar-settings divinityos-bar-settings
	newexe "${FILESDIR}"/system/divinityos-cheatsheet divinityos-cheatsheet
	newexe "${FILESDIR}"/system/divinityos-chafa-logo divinityos-chafa-logo
	newexe "${FILESDIR}"/system/divinityos-music divinityos-music
	newexe "${FILESDIR}"/system/divinityos-mpris divinityos-mpris
	newexe "${FILESDIR}"/system/divinityos-workspace-scroll divinityos-workspace-scroll
	# Waybar IPC shim: rewrites legacy workspace dispatches for Hyprland 0.57.
	insinto /usr/lib/divinityos
	newins "${FILESDIR}"/system/waybar-ipc-shim.c waybar-ipc-shim.c
	$(tc-getCC) -shared -fPIC -o "${D}"/usr/lib/divinityos/waybar-ipc-shim.so \
		"${D}"/usr/lib/divinityos/waybar-ipc-shim.c -ldl || die "failed to build waybar IPC shim"
	rm -f "${D}"/usr/lib/divinityos/waybar-ipc-shim.c
	# Wrap waybar so every launch keeps the IPC shim loaded (workspace clicks).
	exeinto /usr/local/bin
	newexe "${FILESDIR}"/system/waybar-wrapper waybar
	newexe "${FILESDIR}"/system/discord-launcher discord
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/divinityos-refresh divinityos-refresh
	newexe "${FILESDIR}"/system/divinityos-discord-theme divinityos-discord-theme
	newexe "${FILESDIR}"/system/divinityos-spotify-transparency divinityos-spotify-transparency
	newexe "${FILESDIR}"/system/divinityos-stats divinityos-stats
	newexe "${FILESDIR}"/system/divinityos-update-indicator divinityos-update-indicator

	# DivinityOS browser/player theming (Firefox chrome + Spicetify user.css)
	insinto /usr/share/divinityos/rice/firefox
	doins "${FILESDIR}"/rice/firefox/userChrome.css
	doins "${FILESDIR}"/rice/firefox/userContent.css
	doins "${FILESDIR}"/rice/firefox/user.js
	insinto /usr/share/divinityos/rice/spotify
	doins "${FILESDIR}"/rice/spotify/spotify
	insinto /usr/share/divinityos/rice/applications
	doins "${FILESDIR}"/rice/applications/com.github.wwmm.easyeffects.desktop
	insinto /usr/share/divinityos/rice/spicetify
	doins "${FILESDIR}"/rice/spicetify/user.css

	# --- 7. docs ---------------------------------------------------------
	dodoc "${FILESDIR}"/rice/README.rice
	insinto /usr/share/divinityos
	newins "${FILESDIR}"/DIVINITYOS-INFO.txt DIVINITYOS-INFO.txt
}

pkg_postinst() {
	elog "DivinityOS rice installed under /usr/share/divinityos/rice."
	elog ""

	if [[ -x ${EROOT}/usr/bin/divinityos-wallpaper ]]; then
		${EROOT}/usr/bin/divinityos-wallpaper || ewarn "wallpaper generation failed (is rsvg-convert or magick installed?)"
	fi

	if [[ -x ${EROOT}/usr/bin/divinityos-rice ]]; then
		${EROOT}/usr/bin/divinityos-rice --system || ewarn "divinityos-rice --system reported a problem"
	fi

	elog "Re-apply the rice for your own user at any time:"
	elog "  divinityos-rice --user"
	elog ""
	elog "Check whether the compositor picked everything up:"
	elog "  divinityos-rice --doctor"
}

pkg_config() {
	# `emerge --config divinityos-theme/divinityos-theme` re-applies everything
	# idempotently, including for every account in /home.
	einfo "Re-applying the DivinityOS rice"
	${EROOT}/usr/bin/divinityos-rice --system --force || die "divinityos-rice failed"
}
