EAPI=8

inherit toolchain-funcs

DESCRIPTION="ChudOS rice — the black/transparent Hyprland theme, dotfiles and session glue"
HOMEPAGE="https://github.com/ugss96/ChudOS/"
SRC_URI=""

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
IUSE=""

# Only what the rice itself needs at runtime. The desktop stack proper is
# pulled in by chudos-desktop/chudos-desktop.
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
	kde-plasma/breeze
	media-gfx/chafa
	media-sound/playerctl
	x11-libs/libnotify
	|| (
		gnome-base/librsvg
		media-gfx/imagemagick
	)
"

# Files that another package owns are NOT installed from this package's image;
# they are written (with a one-time backup) by `chudos-rice --system` in
# pkg_postinst. That keeps the tree free of file collisions with gtk+,
# gui-apps/sddm, gui-wm/hyprland and friends.

S="${WORKDIR}"

src_install() {
	# --- 1. the rice, kept pristine under /usr/share/chudos/rice ----------
	insinto /usr/share/chudos/rice
	doins -r "${FILESDIR}"/rice/. || die "failed to install rice"

	# --- 1b. selectable dotfiles profiles -------------------------------
	insinto /usr/share/chudos/dotfiles
	doins -r "${FILESDIR}"/dotfiles/. || die "failed to install dotfiles profiles"

	# --- 2. branding assets ---------------------------------------------
	insinto /usr/share/chudos
	# The logo, not the wallpaper: chudos-wallpaper.svg is a 3840x2160 black
	# rectangle, so using it here made hyprlock and the KDE About page draw an
	# invisible black square. chudos-logo.svg is the real 512x512 mark.
	newins "${FILESDIR}"/rice/wallpapers/chudos-logo.svg logo.svg
	if [[ -f "${FILESDIR}"/system/chudos-logo.png ]]; then
		newins "${FILESDIR}"/system/chudos-logo.png chudos-logo.png
	fi
	insinto /usr/share/chudos/wallpaper
	if [[ -f "${FILESDIR}"/rice/wallpapers/chudos-wallpaper.png ]]; then
		newins "${FILESDIR}"/rice/wallpapers/chudos-wallpaper.png chudos-wallpaper.png
		if [[ -f "${FILESDIR}"/rice/wallpapers/chudos-wallpaper-dark.png ]]; then
			newins "${FILESDIR}"/rice/wallpapers/chudos-wallpaper-dark.png chudos-wallpaper-dark.png
		else
			newins "${FILESDIR}"/rice/wallpapers/chudos-wallpaper.png chudos-wallpaper-dark.png
		fi
	elif [[ -f "${FILESDIR}"/rice/wallpapers/variants/3840x2160.png ]]; then
		newins "${FILESDIR}"/rice/wallpapers/variants/3840x2160.png chudos-wallpaper.png
		newins "${FILESDIR}"/rice/wallpapers/variants/3840x2160.png chudos-wallpaper-dark.png
	fi
	# Resolution variants (auto-selected by chudos-wallpaper)
	if compgen -G "${FILESDIR}"/rice/wallpapers/variants/*.png > /dev/null; then
		insinto /usr/share/chudos/rice/wallpapers/variants
		doins "${FILESDIR}"/rice/wallpapers/variants/*.png
	fi

	# --- 2b. system-wide fallbacks (work even before the user rice) ------
	insinto /etc/xdg/kitty
	newins "${FILESDIR}"/rice/kitty/kitty.conf kitty.conf
	insinto /etc/xdg/waybar
	newins "${FILESDIR}"/rice/waybar/config.jsonc config.jsonc
	newins "${FILESDIR}"/rice/waybar/style.css style.css
	insinto /etc/xdg/quickshell
	newins "${FILESDIR}"/rice/quickshell/shell.qml shell.qml
	insinto /etc/sddm.conf.d
	newins "${FILESDIR}"/system/sddm-chudos.conf 10-chudos.conf
	newins "${FILESDIR}"/system/sddm-chudos-lock.conf 30-chudos-lock.conf

	# SDDM greeter styled like the ChudOS hyprlock screen.
	insinto /usr/share/sddm/themes/chudos-lock
	doins "${FILESDIR}"/sddm/chudos-lock/theme.conf
	doins "${FILESDIR}"/sddm/chudos-lock/metadata.desktop
	doins "${FILESDIR}"/sddm/chudos-lock/Main.qml
	doins "${FILESDIR}"/sddm/chudos-lock/arrow.svg

	# --- 3. session environment -----------------------------------------
	insinto /etc/profile.d
	newins "${FILESDIR}"/system/profile.d-chudos.sh chudos.sh
	insinto /etc/environment.d
	newins "${FILESDIR}"/system/environment.d-chudos.conf 10-chudos.conf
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

	# White folder icon overrides (Papirus-ChudOS-Dark inherits Papirus-Dark)
	insinto /usr/share/icons/Papirus-ChudOS-Dark
	doins "${FILESDIR}"/icons/Papirus-ChudOS-Dark/index.theme
	mkdir -p "${ED}/usr/share/icons/Papirus-ChudOS-Dark"
	cp -a "${FILESDIR}"/icons/Papirus-ChudOS-Dark/. "${ED}/usr/share/icons/Papirus-ChudOS-Dark/"

	# xdg-desktop-portal defaults (Hyprland session). Install to /etc so we
	# do not collide with portals.conf / hyprland-portals.conf owned by the
	# xdg-desktop-portal and hyprland packages.
	insinto /etc/xdg-desktop-portal
	if compgen -G "${FILESDIR}"/system/xdg-desktop-portal/*.conf > /dev/null; then
		doins "${FILESDIR}"/system/xdg-desktop-portal/*.conf
	fi

	# --- 4. Wayland session entries --------------------------------------
	# Named `chudos`, not `hyprland`, so we never collide with the upstream
	# package's own desktop file. Only Wayland entries are installed: Hyprland
	# cannot run under X11, and a duplicate xsessions/chudos.desktop made SDDM
	# show the same session twice. The mono rice is the only ChudOS look.
	insinto /usr/share/wayland-sessions
	newins "${FILESDIR}"/system/chudos.desktop chudos.desktop
	newins "${FILESDIR}"/system/chudos-gamescope.desktop chudos-gamescope.desktop

	# --- 4b. application entries ----------------------------------------
	insinto /usr/share/applications
	newins "${FILESDIR}"/system/chudos-settings.desktop chudos-settings.desktop

	# --- 5. OpenRC: first-boot glue -------------------------------------
	exeinto /etc/local.d
	newexe "${FILESDIR}"/system/local.d-chudos.start chudos.start

	# --- 5b. per-login glue ---------------------------------------------
	insinto /etc/xdg/autostart
	newins "${FILESDIR}"/system/chudos-rice-autostart.desktop chudos-rice.desktop
	newins "${FILESDIR}"/system/chudos-plasma-setup.desktop chudos-plasma-setup.desktop

	# Show the fastfetch card in interactive bash/zsh/fish shells that were
	# not started through chudos-shell (TTYs, ssh, other terminals). The
	# CHUDOS_FASTFETCH_SHOWN guard keeps it from printing twice.
	insinto /etc/bash/bashrc.d
	newins "${FILESDIR}"/system/bashrc.d-chudos-fastfetch.bash 00-chudos-fastfetch.bash
	insinto /etc/zsh
	newins "${FILESDIR}"/system/zshrc-chudos-fastfetch zshrc
	insinto /etc/fish/conf.d
	newins "${FILESDIR}"/system/fish-conf-chudos.fish 00-chudos-fastfetch.fish

	# --- 6. helper binaries ---------------------------------------------
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/chudos-rice chudos-rice
	newexe "${FILESDIR}"/system/chudos-session chudos-session
	newexe "${FILESDIR}"/system/chudos-portals chudos-portals
	newexe "${FILESDIR}"/system/chudos-autostart chudos-autostart
	newexe "${FILESDIR}"/system/chudos-dotfiles chudos-dotfiles
	newexe "${FILESDIR}"/system/chudos-wallpaper chudos-wallpaper
	newexe "${FILESDIR}"/system/chudos-accent chudos-accent

	# Shareable colourways: `chudos-accent --apply /usr/share/chudos/colourways/chudos-crimson.json`
	insinto /usr/share/chudos/colourways
	doins "${FILESDIR}"/colourways/chudos-crimson.json

	# Seed waypaper with the ChudOS wallpaper folder + hyprpaper backend
	insinto /etc/skel/.config/waypaper
	newins "${FILESDIR}"/system/waypaper-config.ini config.ini
	newexe "${FILESDIR}"/system/chudos-shot chudos-shot
	newexe "${FILESDIR}"/system/chudos-gaming chudos-gaming
	newexe "${FILESDIR}"/system/chudos-shell chudos-shell
	newexe "${FILESDIR}"/system/chudos-fastfetch chudos-fastfetch
	newexe "${FILESDIR}"/system/chudos-update chudos-update
	newexe "${FILESDIR}"/system/chudos-plasma-setup chudos-plasma-setup
	newexe "${FILESDIR}"/system/chudos-settings chudos-settings
	newexe "${FILESDIR}"/system/chudos-menu chudos-menu
	newexe "${FILESDIR}"/system/chudos-actions chudos-actions
	newexe "${FILESDIR}"/system/chudos-bar-switch chudos-bar-switch
	newexe "${FILESDIR}"/system/chudos-bar-settings chudos-bar-settings
	newexe "${FILESDIR}"/system/chudos-cheatsheet chudos-cheatsheet
	newexe "${FILESDIR}"/system/chudos-chafa-logo chudos-chafa-logo
	newexe "${FILESDIR}"/system/chudos-music chudos-music
	newexe "${FILESDIR}"/system/chudos-mpris chudos-mpris
	newexe "${FILESDIR}"/system/chudos-workspace-scroll chudos-workspace-scroll
	# Waybar IPC shim: rewrites legacy workspace dispatches for Hyprland 0.57.
	insinto /usr/lib/chudos
	newins "${FILESDIR}"/system/waybar-ipc-shim.c waybar-ipc-shim.c
	$(tc-getCC) -shared -fPIC -o "${D}"/usr/lib/chudos/waybar-ipc-shim.so \
		"${D}"/usr/lib/chudos/waybar-ipc-shim.c -ldl || die "failed to build waybar IPC shim"
	rm -f "${D}"/usr/lib/chudos/waybar-ipc-shim.c
	# Wrap waybar so every launch keeps the IPC shim loaded (workspace clicks).
	exeinto /usr/local/bin
	newexe "${FILESDIR}"/system/waybar-wrapper waybar
	newexe "${FILESDIR}"/system/discord-launcher discord
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/chudos-refresh chudos-refresh
	newexe "${FILESDIR}"/system/chudos-discord-theme chudos-discord-theme
	newexe "${FILESDIR}"/system/chudos-spotify-transparency chudos-spotify-transparency
	newexe "${FILESDIR}"/system/chudos-stats chudos-stats
	newexe "${FILESDIR}"/system/chudos-update-indicator chudos-update-indicator

	# ChudOS browser/player theming (Firefox chrome + Spicetify user.css)
	insinto /usr/share/chudos/rice/firefox
	doins "${FILESDIR}"/rice/firefox/userChrome.css
	doins "${FILESDIR}"/rice/firefox/userContent.css
	doins "${FILESDIR}"/rice/firefox/user.js
	insinto /usr/share/chudos/rice/spotify
	doins "${FILESDIR}"/rice/spotify/spotify
	insinto /usr/share/chudos/rice/applications
	doins "${FILESDIR}"/rice/applications/com.github.wwmm.easyeffects.desktop
	insinto /usr/share/chudos/rice/spicetify
	doins "${FILESDIR}"/rice/spicetify/user.css

	# --- 7. docs ---------------------------------------------------------
	dodoc "${FILESDIR}"/rice/README.rice
	insinto /usr/share/chudos
	newins "${FILESDIR}"/CHUDOS-INFO.txt CHUDOS-INFO.txt
}

pkg_postinst() {
	elog "ChudOS rice installed under /usr/share/chudos/rice."
	elog ""

	if [[ -x ${EROOT}/usr/bin/chudos-wallpaper ]]; then
		${EROOT}/usr/bin/chudos-wallpaper || ewarn "wallpaper generation failed (is rsvg-convert or magick installed?)"
	fi

	if [[ -x ${EROOT}/usr/bin/chudos-rice ]]; then
		${EROOT}/usr/bin/chudos-rice --system || ewarn "chudos-rice --system reported a problem"
	fi

	elog "Re-apply the rice for your own user at any time:"
	elog "  chudos-rice --user"
	elog ""
	elog "Check whether the compositor picked everything up:"
	elog "  chudos-rice --doctor"
}

pkg_config() {
	# `emerge --config chudos-theme/chudos-theme` re-applies everything
	# idempotently, including for every account in /home.
	einfo "Re-applying the ChudOS rice"
	${EROOT}/usr/bin/chudos-rice --system --force || die "chudos-rice failed"
}
