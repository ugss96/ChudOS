EAPI=8

inherit toolchain-funcs

DESCRIPTION="DopeOS rice — the black/transparent Hyprland theme, dotfiles and session glue"
HOMEPAGE="https://github.com/ugss96/DopeOS/"
SRC_URI=""

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
IUSE=""

# Only what the rice itself needs at runtime. The desktop stack proper is
# pulled in by dopeos-desktop/dopeos-desktop.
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
# they are written (with a one-time backup) by `dopeos-rice --system` in
# pkg_postinst. That keeps the tree free of file collisions with gtk+,
# gui-apps/sddm, gui-wm/hyprland and friends.

S="${WORKDIR}"

src_install() {
	# --- 1. the rice, kept pristine under /usr/share/dopeos/rice ----------
	insinto /usr/share/dopeos/rice
	doins -r "${FILESDIR}"/rice/. || die "failed to install rice"

	# --- 1b. selectable dotfiles profiles -------------------------------
	insinto /usr/share/dopeos/dotfiles
	doins -r "${FILESDIR}"/dotfiles/. || die "failed to install dotfiles profiles"

	# --- 2. branding assets ---------------------------------------------
	insinto /usr/share/dopeos
	# The logo, not the wallpaper: dopeos-wallpaper.svg is a 3840x2160 black
	# rectangle, so using it here made hyprlock and the KDE About page draw an
	# invisible black square. dopeos-logo.svg is the real 512x512 mark.
	newins "${FILESDIR}"/rice/wallpapers/dopeos-logo.svg logo.svg
	if [[ -f "${FILESDIR}"/system/dopeos-logo.png ]]; then
		newins "${FILESDIR}"/system/dopeos-logo.png dopeos-logo.png
	fi
	insinto /usr/share/dopeos/wallpaper
	if [[ -f "${FILESDIR}"/rice/wallpapers/dopeos-wallpaper.png ]]; then
		newins "${FILESDIR}"/rice/wallpapers/dopeos-wallpaper.png dopeos-wallpaper.png
		if [[ -f "${FILESDIR}"/rice/wallpapers/dopeos-wallpaper-dark.png ]]; then
			newins "${FILESDIR}"/rice/wallpapers/dopeos-wallpaper-dark.png dopeos-wallpaper-dark.png
		else
			newins "${FILESDIR}"/rice/wallpapers/dopeos-wallpaper.png dopeos-wallpaper-dark.png
		fi
	elif [[ -f "${FILESDIR}"/rice/wallpapers/variants/3840x2160.png ]]; then
		newins "${FILESDIR}"/rice/wallpapers/variants/3840x2160.png dopeos-wallpaper.png
		newins "${FILESDIR}"/rice/wallpapers/variants/3840x2160.png dopeos-wallpaper-dark.png
	fi
	# Resolution variants (auto-selected by dopeos-wallpaper)
	if compgen -G "${FILESDIR}"/rice/wallpapers/variants/*.png > /dev/null; then
		insinto /usr/share/dopeos/rice/wallpapers/variants
		doins "${FILESDIR}"/rice/wallpapers/variants/*.png
	fi

	# --- 2b. system-wide fallbacks (work even before the user rice) ------
	insinto /etc/xdg/kitty
	newins "${FILESDIR}"/rice/kitty/kitty.conf kitty.conf
	insinto /etc/xdg/quickshell
	newins "${FILESDIR}"/rice/quickshell/shell.qml shell.qml
	insinto /etc/sddm.conf.d
	newins "${FILESDIR}"/system/sddm-dopeos.conf 10-dopeos.conf
	newins "${FILESDIR}"/system/sddm-dopeos-lock.conf 30-dopeos-lock.conf

	# SDDM greeter styled like the DopeOS hyprlock screen.
	insinto /usr/share/sddm/themes/dopeos-lock
	doins "${FILESDIR}"/sddm/dopeos-lock/theme.conf
	doins "${FILESDIR}"/sddm/dopeos-lock/metadata.desktop
	doins "${FILESDIR}"/sddm/dopeos-lock/Main.qml
	doins "${FILESDIR}"/sddm/dopeos-lock/arrow.svg

	# --- 3. session environment -----------------------------------------
	insinto /etc/profile.d
	newins "${FILESDIR}"/system/profile.d-dopeos.sh dopeos.sh
	insinto /etc/environment.d
	newins "${FILESDIR}"/system/environment.d-dopeos.conf 10-dopeos.conf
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

	# White folder icon overrides (Papirus-DopeOS-Dark inherits Papirus-Dark)
	insinto /usr/share/icons/Papirus-DopeOS-Dark
	doins "${FILESDIR}"/icons/Papirus-DopeOS-Dark/index.theme
	mkdir -p "${ED}/usr/share/icons/Papirus-DopeOS-Dark"
	cp -a "${FILESDIR}"/icons/Papirus-DopeOS-Dark/. "${ED}/usr/share/icons/Papirus-DopeOS-Dark/"

	# xdg-desktop-portal defaults (Hyprland session). Install to /etc so we
	# do not collide with portals.conf / hyprland-portals.conf owned by the
	# xdg-desktop-portal and hyprland packages.
	insinto /etc/xdg-desktop-portal
	if compgen -G "${FILESDIR}"/system/xdg-desktop-portal/*.conf > /dev/null; then
		doins "${FILESDIR}"/system/xdg-desktop-portal/*.conf
	fi

	# --- 4. Wayland session entries --------------------------------------
	# Named `dopeos`, not `hyprland`, so we never collide with the upstream
	# package's own desktop file. Only Wayland entries are installed: Hyprland
	# cannot run under X11, and a duplicate xsessions/dopeos.desktop made SDDM
	# show the same session twice. The mono rice is the only DopeOS look.
	insinto /usr/share/wayland-sessions
	newins "${FILESDIR}"/system/dopeos.desktop dopeos.desktop
	newins "${FILESDIR}"/system/dopeos-gamescope.desktop dopeos-gamescope.desktop

	# --- 4b. application entries ----------------------------------------
	insinto /usr/share/applications
	newins "${FILESDIR}"/system/dopeos-settings.desktop dopeos-settings.desktop

	# --- 5. OpenRC: first-boot glue -------------------------------------
	exeinto /etc/local.d
	newexe "${FILESDIR}"/system/local.d-dopeos.start dopeos.start

	# --- 5b. per-login glue ---------------------------------------------
	insinto /etc/xdg/autostart
	newins "${FILESDIR}"/system/dopeos-rice-autostart.desktop dopeos-rice.desktop
	newins "${FILESDIR}"/system/dopeos-plasma-setup.desktop dopeos-plasma-setup.desktop

	# Show the fastfetch card in interactive bash/zsh/fish shells that were
	# not started through dopeos-shell (TTYs, ssh, other terminals). The
	# DOPEOS_FASTFETCH_SHOWN guard keeps it from printing twice.
	insinto /etc/bash/bashrc.d
	newins "${FILESDIR}"/system/bashrc.d-dopeos-fastfetch.bash 00-dopeos-fastfetch.bash
	insinto /etc/zsh
	newins "${FILESDIR}"/system/zshrc-dopeos-fastfetch zshrc
	insinto /etc/fish/conf.d
	newins "${FILESDIR}"/system/fish-conf-dopeos.fish 00-dopeos-fastfetch.fish

	# --- 6. helper binaries ---------------------------------------------
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/dopeos-rice dopeos-rice
	newexe "${FILESDIR}"/system/dopeos-session dopeos-session
	newexe "${FILESDIR}"/system/dopeos-portals dopeos-portals
	newexe "${FILESDIR}"/system/dopeos-autostart dopeos-autostart
	newexe "${FILESDIR}"/system/dopeos-dotfiles dopeos-dotfiles
	newexe "${FILESDIR}"/system/dopeos-wallpaper dopeos-wallpaper
	newexe "${FILESDIR}"/system/dopeos-accent dopeos-accent

	# Shareable colourways: `dopeos-accent --apply /usr/share/dopeos/colourways/dopeos-crimson.json`
	insinto /usr/share/dopeos/colourways
	doins "${FILESDIR}"/colourways/dopeos-crimson.json

	# Seed waypaper with the DopeOS wallpaper folder + hyprpaper backend
	insinto /etc/skel/.config/waypaper
	newins "${FILESDIR}"/system/waypaper-config.ini config.ini
	newexe "${FILESDIR}"/system/dopeos-shot dopeos-shot
	newexe "${FILESDIR}"/system/dopeos-gaming dopeos-gaming
	newexe "${FILESDIR}"/system/dopeos-shell dopeos-shell
	newexe "${FILESDIR}"/system/dopeos-fastfetch dopeos-fastfetch
	newexe "${FILESDIR}"/system/dopeos-update dopeos-update
	newexe "${FILESDIR}"/system/dopeos-plasma-setup dopeos-plasma-setup
	newexe "${FILESDIR}"/system/dopeos-settings dopeos-settings
	newexe "${FILESDIR}"/system/dopeos-menu dopeos-menu
	newexe "${FILESDIR}"/system/dopeos-actions dopeos-actions
	newexe "${FILESDIR}"/system/dopeos-bar-switch dopeos-bar-switch
	newexe "${FILESDIR}"/system/dopeos-bar-settings dopeos-bar-settings
	newexe "${FILESDIR}"/system/dopeos-cheatsheet dopeos-cheatsheet
	newexe "${FILESDIR}"/system/dopeos-chafa-logo dopeos-chafa-logo
	newexe "${FILESDIR}"/system/dopeos-music dopeos-music
	newexe "${FILESDIR}"/system/dopeos-mpris dopeos-mpris
	newexe "${FILESDIR}"/system/dopeos-workspace-scroll dopeos-workspace-scroll
	# Waybar IPC shim: rewrites legacy workspace dispatches for Hyprland 0.57.
	insinto /usr/lib/dopeos
	newins "${FILESDIR}"/system/waybar-ipc-shim.c waybar-ipc-shim.c
	$(tc-getCC) -shared -fPIC -o "${D}"/usr/lib/dopeos/waybar-ipc-shim.so \
		"${D}"/usr/lib/dopeos/waybar-ipc-shim.c -ldl || die "failed to build waybar IPC shim"
	rm -f "${D}"/usr/lib/dopeos/waybar-ipc-shim.c
	# Wrap waybar so every launch keeps the IPC shim loaded (workspace clicks).
	exeinto /usr/local/bin
	newexe "${FILESDIR}"/system/waybar-wrapper waybar
	newexe "${FILESDIR}"/system/discord-launcher discord
	exeinto /usr/bin
	newexe "${FILESDIR}"/system/dopeos-refresh dopeos-refresh
	newexe "${FILESDIR}"/system/dopeos-discord-theme dopeos-discord-theme
	newexe "${FILESDIR}"/system/dopeos-spotify-transparency dopeos-spotify-transparency
	newexe "${FILESDIR}"/system/dopeos-stats dopeos-stats
	newexe "${FILESDIR}"/system/dopeos-update-indicator dopeos-update-indicator

	# DopeOS browser/player theming (Firefox chrome + Spicetify user.css)
	insinto /usr/share/dopeos/rice/firefox
	doins "${FILESDIR}"/rice/firefox/userChrome.css
	doins "${FILESDIR}"/rice/firefox/userContent.css
	doins "${FILESDIR}"/rice/firefox/user.js
	insinto /usr/share/dopeos/rice/spotify
	doins "${FILESDIR}"/rice/spotify/spotify
	insinto /usr/share/dopeos/rice/applications
	doins "${FILESDIR}"/rice/applications/com.github.wwmm.easyeffects.desktop
	insinto /usr/share/dopeos/rice/spicetify
	doins "${FILESDIR}"/rice/spicetify/user.css

	# --- 7. docs ---------------------------------------------------------
	dodoc "${FILESDIR}"/rice/README.rice
	insinto /usr/share/dopeos
	newins "${FILESDIR}"/DOPEOS-INFO.txt DOPEOS-INFO.txt
}

pkg_postinst() {
	elog "DopeOS rice installed under /usr/share/dopeos/rice."
	elog ""

	if [[ -x ${EROOT}/usr/bin/dopeos-wallpaper ]]; then
		${EROOT}/usr/bin/dopeos-wallpaper || ewarn "wallpaper generation failed (is rsvg-convert or magick installed?)"
	fi

	if [[ -x ${EROOT}/usr/bin/dopeos-rice ]]; then
		${EROOT}/usr/bin/dopeos-rice --system || ewarn "dopeos-rice --system reported a problem"
	fi

	elog "Re-apply the rice for your own user at any time:"
	elog "  dopeos-rice --user"
	elog ""
	elog "Check whether the compositor picked everything up:"
	elog "  dopeos-rice --doctor"
}

pkg_config() {
	# `emerge --config dopeos-theme/dopeos-theme` re-applies everything
	# idempotently, including for every account in /home.
	einfo "Re-applying the DopeOS rice"
	${EROOT}/usr/bin/dopeos-rice --system --force || die "dopeos-rice failed"
}
