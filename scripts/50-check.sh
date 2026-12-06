#!/usr/bin/env bash
# Stage 99 — integrity checks across the tree. Run before a release.
set -Eeuo pipefail
GOTHANGELOSOS_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export GOTHANGELOSOS_ROOT
source "${GOTHANGELOSOS_ROOT}/scripts/lib/common.sh"

step "check: GothAngelsOS ${GOTHANGELOSOS_VERSION_FULL}"
fail=0
note() { printf '  %-6s %s\n' "$1" "$2" >&2; }
bad()  { note FAIL "$1"; fail=$((fail + 1)); }
good() { note ok   "$1"; }

# 1. every package directory has a Manifest and a metadata.xml
while IFS= read -r e; do
	d="$(dirname -- "$e")"
	rel="${d#${GOTHANGELOSOS_ROOT}/}"
	if [[ -f "${d}/Manifest" ]]; then good "Manifest ${rel}"
	elif grep -qE '^SRC_URI=""' "$e" 2>/dev/null; then
		# A no-distfile ebuild (SRC_URI="") needs no Manifest: there is nothing
		# to checksum. The gothangelsos-theme package installs only in-tree files.
		good "Manifest not required (no SRC_URI) ${rel}"
	else bad "missing Manifest in ${rel}"; fi
	if [[ -f "${d}/metadata.xml" ]]; then good "metadata ${rel}"
	else bad "missing metadata.xml in ${rel}"; fi
done < <(find "${GOTHANGELOSOS_ROOT}/overlay" -mindepth 3 -maxdepth 3 -name '*.ebuild' | sort)

# 2. branding consistency
if grep -q "ID=${GOTHANGELOSOS_ID}" "${GOTHANGELOSOS_ROOT}/branding/os-release"; then good "os-release ID"
else bad "os-release ID mismatch"; fi

# 3. kernel patchset is pinned
# Format: name | url | sha256 | target-series | description
# An empty patchset is valid: GothAngelsOS prefers a stock LTS kernel over carrying a
# patch it cannot explain. What must never happen is an entry that is missing
# its URL or hash, because fetch-patches.sh would then either fail at build
# time or silently skip the patch.
patch_entries="$(grep -vE '^[[:space:]]*(#|$)' "${GOTHANGELOSOS_ROOT}/kernel/patchset.conf" || true)"
if [[ -z "$patch_entries" ]]; then
	good "patchset empty (stock LTS, no patches)"
elif grep -qvE '^[a-zA-Z0-9_.-]+\|https?://[^|]+\|[0-9a-f]{64}\|[^|]+\|.+' <<<"$patch_entries"; then
	bad "patchset.conf has a malformed entry (name|url|sha256|series|description)"
else
	good "patchset has sources"
fi

# 3b. the single-source-of-truth symlinks resolve
for link in desktop kernel/gothangelsos-fragment.config; do
	if [[ -e "${GOTHANGELOSOS_ROOT}/${link}" ]]; then good "symlink ${link}"
	else bad "broken symlink ${link}"; fi
done

# 4. installer crate parses
if have cargo; then
	if cargo metadata --manifest-path "${GOTHANGELOSOS_ROOT}/installer/Cargo.toml" --format-version 1 >/dev/null 2>&1; then
		good "installer Cargo.toml"
	else bad "installer Cargo.toml invalid"; fi
else note skip "cargo not installed"; fi

# 5. shell syntax (scripts/, kernel/fetch-patches.sh, installer/vendor.sh, build.sh)
while IFS= read -r s; do
	if bash -n "${s}"; then good "sh ${s#${GOTHANGELOSOS_ROOT}/}"
	else bad "sh syntax ${s#${GOTHANGELOSOS_ROOT}/}"; fi
done < <(
	{
		# installer/vendor is third-party source, checked in verbatim
		# (some upstreams ship CRLF scripts). It is not ours to rewrite.
		find "${GOTHANGELOSOS_ROOT}" \
			\( -path "${GOTHANGELOSOS_ROOT}/build" -o -path "${GOTHANGELOSOS_ROOT}/installer/vendor" \) -prune \
			-o -name '*.sh' -print
		printf '%s\n' "${GOTHANGELOSOS_ROOT}/build.sh"
	} | sort -u
)

# 6. required rice files exist
for f in desktop/hypr/hyprland.lua desktop/hypr/gothangelsos-colors.lua desktop/waybar/config.jsonc desktop/wofi/config; do
	[[ -f "${GOTHANGELOSOS_ROOT}/${f}" ]] && good "rice ${f}" || bad "missing rice file ${f}"
done
grep -Fq 'org.mpris.MediaPlayer2.gothangelsos' "${GOTHANGELOSOS_ROOT}/desktop/hypr/hyprland.lua" \
	&& good "hyprland autostarts the mpris pill bridge" \
	|| bad "hyprland mpris bridge autostart missing"

# 7. regressions that broke the 1.01 release: CPU-FLAGS binaries and overlays
if grep -q 'dev-python/numpy dev-cpp/eigen' "${GOTHANGELOSOS_ROOT}/scripts/30-rootfs.sh"; then
	good "CPU_FLAGS-sensitive packages rebuilt"
else bad "no CPU_FLAGS-sensitive rebuild in 30-rootfs.sh"; fi
if grep -q "exclude='/var/db/repos/guru'" "${GOTHANGELOSOS_ROOT}/scripts/30-rootfs.sh"; then
	bad "third-party overlays excluded from rootfs (breaks @world)"
else good "third-party overlays shipped in rootfs"; fi
if grep -q 'kde-frameworks/kconfig qml' "${GOTHANGELOSOS_ROOT}/config/package.use/gaming"; then
	good "kconfig qml USE preset"
else bad "kconfig qml USE missing"; fi

# 8. binary-package updater + native logind power + detailed stats
if grep -q -- '--getbinpkg' "${GOTHANGELOSOS_ROOT}/config/make.conf"; then
	good "emerge defaults prefer binpkgs (--getbinpkg)"
else bad "EMERGE_DEFAULT_OPTS lacks --getbinpkg"; fi
if grep -Eq -- '--binpkg-respect-use=n|--getbinpkgonly|(^|[[:space:]])-G([[:space:]]|$)|(^|[[:space:]])-K([[:space:]]|$)' \
	"${GOTHANGELOSOS_ROOT}/config/make.conf"; then
	bad "forbidden binary flag in make.conf"
else good "make.conf never forces wrong-USE binaries"; fi
if grep -q 'binpackages/23.0/x86-64-v3' "${GOTHANGELOSOS_ROOT}/config/binrepos.conf/gentoo.conf" 2>/dev/null; then
	good "v3 binhost pinned"
else bad "v3 binhost config missing"; fi
for s in 10-bootstrap.sh 30-rootfs.sh; do
	grep -q 'config/binrepos.conf/gentoo.conf' "${GOTHANGELOSOS_ROOT}/scripts/${s}" \
		&& good "binhost installed by ${s}" || bad "${s} does not install binhost config"
done
UPDATER="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-update"
grep -q 'prefers prebuilt binaries; falls back to source' "$UPDATER" \
	&& good "updater binary message" || bad "updater still claims source-only"
if grep -Eq -- '--binpkg-respect-use=n|--getbinpkgonly' "$UPDATER"; then
	bad "updater forces wrong-USE binaries"
else good "updater keeps strict USE matching"; fi
grep -qF -- '--binpkg-changed-deps=n' "$UPDATER" \
	&& grep -qF -- '--strict-use' "$UPDATER" \
	&& grep -qF -- '--respect-use' "$UPDATER" \
	&& grep -qF -- '--fast-binpkg' "$UPDATER" \
	&& good "updater has fast and strict-use controls" || bad "updater lacks binary-first controls"
grep -qF -- '--buildpkg' "$UPDATER" \
	&& good "updater can cache builds" || bad "updater lacks buildpkg mode"
grep -qF -- '--no-compile' "$UPDATER" && grep -qF 'count_plan' "$UPDATER" \
	&& grep -qF '^[[:space:]]*\[ebuild' "$UPDATER" \
	&& good "updater can refuse all source builds" || bad "updater lacks no-compile pre-flight"
grep -q 'reboot with: loginctl reboot' "$UPDATER" \
	&& good "logind reboot hint" || bad "stale reboot hint"
grep -qF '/^\[(ebuild|binary)/' "${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/waybar/scripts/updates.sh" \
	&& good "binary-aware update counter" || bad "update counter ignores binaries"
INDICATOR="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-update-indicator"
grep -qF -- '--clear)' "$INDICATOR" \
	&& grep -qF 'update-indicator.busy' "$INDICATOR" \
	&& grep -qF '/var/log/gothangelsos-update.log' "$INDICATOR" \
	&& good "update badge invalidates stale cache" || bad "update badge can show a stale count"
RICE="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice"
grep -A8 '"custom/update":' "$RICE/waybar/config.jsonc" | grep -q '"interval": 60' \
	&& good "update badge polls quickly" || bad "update badge poll interval too slow"
grep -qF 'flatpak_user_env' "$UPDATER" \
	&& grep -qF 'update --user -y --noninteractive' "$UPDATER" \
	&& grep -qF 'SUDO_USER' "$UPDATER" \
	&& good "updater covers user flatpaks" || bad "updater misses user flatpaks"
if grep -Rq 'systemctl' "$RICE/hypr/hypridle.conf" "$RICE/wlogout/layout"; then
	bad "stale systemctl power action"
else good "power actions use loginctl only"; fi
for verb in 'loginctl suspend' 'loginctl hibernate' 'loginctl reboot' 'loginctl poweroff'; do
	grep -q "\"action\" : \"${verb}\"" "$RICE/wlogout/layout" \
		&& good "wlogout: ${verb}" || bad "wlogout missing ${verb}"
done
grep -q '"custom/power"' "$RICE/waybar/config.jsonc" \
	&& good "waybar power widget present" || bad "waybar power widget missing"
grep -q '"format": "⏻"' "$RICE/waybar/config.jsonc" \
	&& good "power glyph matches" || bad "power glyph wrong"
grep -q '"on-click": "wlogout"' "$RICE/waybar/config.jsonc" \
	&& good "power widget opens wlogout" || bad "power widget click wrong"
grep -q '#custom-power' "$RICE/waybar/style.css" \
	&& good "power widget styled" || bad "power widget unstyled"
MONO="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/dotfiles/mono/waybar"
grep -q '"custom/power"' "$MONO/config.jsonc" \
	&& good "mono dotfiles power widget present" || bad "mono dotfiles power widget missing"
grep -q '#custom-power' "$MONO/style.css" \
	&& good "mono dotfiles power widget styled" || bad "mono dotfiles power widget unstyled"
DOLPHIN="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/plasma/dolphinrc"
grep -q '^ColorScheme=DeepBlack$' "$DOLPHIN" \
	&& good "Dolphin uses Deep Black" || bad "Dolphin color scheme missing"
grep -q 'plasma/dolphinrc' "${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-rice" \
	&& good "Dolphin config is rice-managed" || bad "Dolphin config not installed"
grep -Fq 'class = "^(org\\.kde\\.dolphin|dolphin)$"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq '["org.kde.dolphin"] = "0.88 override 0.84 override"' "$RICE/hypr/hyprland.lua" \
	&& good "Dolphin translucency rule" || bad "Dolphin translucency rule missing"
SPOTCSS="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/spicetify/user.css"
SPOTSHIM="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-spotify-transparency"
SPOTLAUNCH="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/spotify/spotify"
grep -Fq 'class = "^(spotify|Spotify)$"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq 'opacity = "1.0 override 1.0 override"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq 'prop = "opacity_override"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq 'prop = "opacity_inactive_override"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq '.Root__now-playing-bar,' "$SPOTCSS" \
	&& grep -Fq '[aria-hidden="true"] > div' "$SPOTCSS" \
	&& grep -Fq '#main {' "$SPOTCSS" \
	&& grep -Fq 'rgba(0, 0, 0, .82)' "$SPOTCSS" \
	&& grep -Fq 'LD_AUDIT' "$SPOTLAUNCH" \
	&& grep -Fq -- '--ozone-platform=x11' "$SPOTLAUNCH" \
	&& grep -Fq 'gothangelsos-spotify-transparency' "$SPOTSHIM" \
	&& grep -q 'gothangelsos-spotify-transparency' "${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/gothangelsos-theme-1.0-r53.ebuild" \
	&& good "Spotify transparent window, glass veil, solid white text" || bad "Spotify still has a grey veil"
DISCSS="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/discord/gothangelsos-discord.css"
DISCSH="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-discord-theme"
grep -Fq 'class = "^(discord|discord-canary)$"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq 'opacity = "0.88 override 0.84 override"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq '["discord-canary"] = "0.88 override 0.84 override"' "$RICE/hypr/hyprland.lua" \
	&& grep -Fq 'Vencord' "$DISCSH" \
	&& grep -Fq 'color: #FFFFFF !important;' "$DISCSS" \
	&& grep -Fq '[class*="button"] svg *' "$DISCSS" \
	&& grep -Fq 'rgba(255, 255, 255, .68)' "$DISCSS" \
	&& grep -Fq 'data-slate-editor="true"' "$DISCSS" \
	&& grep -Fq 'data-slate-leaf' "$DISCSS" \
	&& grep -Fq 'avatarSpeakingOutline_' "$DISCSS" \
	&& grep -Fq '[class*="voiceUser_"][class*="speaking_"] [class*="avatar_"]' "$DISCSS" \
	&& grep -Fq '[class*="speaking_"] [class*="avatar"]' "$DISCSS" \
	&& grep -Fq '#5865F2' "$DISCSS" \
	&& ! grep -Fq '#23a559' "$DISCSS" \
	&& grep -Fq '.mention,' "$DISCSS" \
	&& grep -Fq 'rgba(59, 130, 246, .22)' "$DISCSS" \
	&& grep -Fq '[class*="message"][class*="mentioned"] .mention' "$DISCSS" \
	&& ! grep -Fq 'inset 3px 0 0 #F23F42' "$DISCSS" \
	&& ! grep -Fq -- '--message-mentioned-background-default' "$DISCSS" \
	&& grep -Fq '[role="option"]' "$DISCSS" \
	&& grep -Fq ':focus-visible' "$DISCSS" \
	&& grep -Fq 'outline-offset: -1px' "$DISCSS" \
	&& grep -q 'gothangelsos-discord-theme' "${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/gothangelsos-theme-1.0-r53.ebuild" \
	&& good "Discord glass, white buttons, dim composer, blue ring, blue mentions, red pings, keyboard outlines" || bad "Discord glass injection missing"
grep -Fq '[class*="volume_"] [class*="progressFill_"]' "$DISCSS" \
	&& grep -Fq '[class*="progressKnob_"]' "$DISCSS" \
	&& grep -Fq '#create-join-button svg path' "$DISCSS" \
	&& grep -Fq '[aria-label*="gif" i] svg' "$DISCSS" \
	&& grep -Fq 'clip-path: inset(8.33% round 3px)' "$DISCSS" \
	&& grep -Fq '[aria-label*="gif" i] svg path' "$DISCSS" \
	&& grep -Fq '[class*="menuContainer_"]' "$DISCSS" \
	&& grep -Fq '[class*="expressionPicker"]' "$DISCSS" \
	&& grep -Fq '[class*="stickerPicker"]' "$DISCSS" \
	&& grep -Fq '[class*="expressionPicker"] [class*="popout"]' "$DISCSS" \
	&& grep -Fq '[class*="animatedHalfPillContainer_"]' "$DISCSS" \
	&& grep -Fq '[data-list-item-id^="guildsnav"] [class*="badge"]' "$DISCSS" \
	&& grep -Fq '[class*="message"][class*="mentioned"]' "$DISCSS" \
	&& grep -Fq 'rgba(239, 68, 68, .14)' "$DISCSS" \
	&& ! grep -Fq '):not([class*="mention"]):is(' "$DISCSS" \
	&& good "Discord volume, add/GIF/emoji icons, fitted picker submenus, server dots, red ping rows" \
	|| bad "Discord scoped icon/indicator fixes missing"
KVWEB="${RICE}/kvantum/GothAngelsOSDark/GothAngelsOSDark.kvconfig"
grep -q '^theme=GothAngelsOSDark$' "${RICE}/kvantum/kvantum.kvconfig" \
	&& [[ -f "$KVWEB" && -f "${KVWEB%.kvconfig}.svg" ]] \
	&& grep -q '^transparent_dolphin_view=true$' "$KVWEB" \
	&& grep -q '^window.color=#00000000$' "$KVWEB" \
	&& good "GothAngelsOS greyscale glass Kvantum theme" || bad "GothAngelsOS Kvantum theme missing"
grep -q '^BackgroundNormal=0,0,0,0$' "${RICE}/color-schemes/DeepBlack.colors" \
	&& good "Deep Black view is transparent" || bad "Deep Black view still opaque"
ACCENT="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-accent"
grep -Fq 'def apply_icon_accent(rgb):' "$ACCENT" \
	&& grep -Fq 'BLUE_ICON_RE' "$ACCENT" \
	&& grep -Fq 'gtk-update-icon-cache' "$ACCENT" \
	&& good "wallpaper-driven folder icon accents" || bad "folder icon accents missing"
grep -qE '^kde-apps/ark$' "${GOTHANGELOSOS_ROOT}/config/sets/desktop" \
	&& grep -qE '^kde-apps/ark zip$' "${GOTHANGELOSOS_ROOT}/config/package.use/00-global" \
	&& good "archive extraction via ark" || bad "ark missing zip support"
LOCK="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/hypr/hyprlock.conf"
grep -q 'placeholder_text = <span foreground="##' "$LOCK" \
	&& good "hyprlock placeholder color escaped" || bad "hyprlock placeholder markup truncated"
! grep -Eq '^[[:space:]]*(grace|no_fade_in)[[:space:]]*=' "$LOCK" \
	&& good "hyprlock has no removed options" || bad "hyprlock uses removed options"
IDLE="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/rice/hypr/hypridle.conf"
grep -q "hl.dispatch(hl.dsp.dpms({ action = \"off\" }))" "$IDLE" \
	&& good "DPMS off uses Lua dispatcher" || bad "DPMS off still uses old syntax"
grep -q 'brightnessctl -c backlight' "$IDLE" \
	&& good "idle dim targets backlights only" || bad "idle dim still targets keyboard LEDs"
grep -q 'hyprlock --grace 0 --no-fade-in' "$IDLE" \
	&& good "lock cmd passes hyprlock flags" || bad "lock cmd misses hyprlock flags"
grep -q '"ipc": false' "$RICE/waybar/config.jsonc" \
	&& good "waybar IPC warning disabled" || bad "waybar IPC still warns"
STATS="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-stats"
grep -q 'def ram_details' "$STATS" && grep -q 'used / %.1fG' "$STATS" \
	&& good "RAM shows used/total" || bad "RAM still percentage-only"
grep -q 'def core_temperatures' "$STATS" && grep -q '<small>c%d</small>' "$STATS" \
	&& good "per-core usage/temp rows" || bad "per-core stats missing"
grep -q 'gothangelsos-stats-catcher' "$STATS" && grep -q 'button-press-event' "$STATS" \
	&& good "stats dropdown dismisses on outside click" || bad "stats dropdown has no outside-click dismiss"
grep -q 'for version in ("0.1", "1.0")' "$STATS" && grep -q 'GtkLayerShell.Edge.TOP, 100' "$STATS" \
	&& good "stats uses layer-shell below the top bar" || bad "stats fallback leaves an empty window"

MUSIC="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-music"
grep -q 'fallback_position' "$MUSIC" && grep -q 'hl.dsp.window.move' "$MUSIC" \
	&& good "music dropdown anchors under the bar" || bad "music dropdown can land in the middle"
grep -q 'def slide_down' "$MUSIC" && grep -q 'PANEL_SIZE \* eased' "$MUSIC" \
	&& good "music panel slides downwards" || bad "music panel does not slide downwards"
grep -q 'GaussianBlur(radius=2.5)' "$MUSIC" \
	&& good "music art is lightly frosted" || bad "music art frosting is wrong"
grep -q '#music-card { background-image: url' "$MUSIC" \
	&& grep -q 'background-size: cover' "$MUSIC" \
	&& good "song image fills the whole card" || bad "song image is not the card background"
grep -q 'convert("RGB")' "$MUSIC" && grep -q 'def art_is_light' "$MUSIC" \
	&& good "music cover art stays in colour" || bad "music cover art is still greyscale"
SPOTIFY_CSS="${RICE}/spicetify/user.css"
grep -q '^  --gothangelsos-glass: rgba(20, 20, 26, \.005);$' "$SPOTIFY_CSS" \
	&& grep -q -- '--gothangelsos-outline: rgba(232, 232, 232, .06)' "$SPOTIFY_CSS" \
	&& grep -Fq -- '--spice-main: transparent !important;' "$SPOTIFY_CSS" \
	&& grep -Fq -- '--spice-sidebar: #000000 !important;' "$SPOTIFY_CSS" \
	&& grep -Fq 'background-image: none !important;' "$SPOTIFY_CSS" \
	&& grep -Fq '::after {' "$SPOTIFY_CSS" \
	&& grep -Fq -- 'button, [role="button"], button *, [role="button"] * {' "$SPOTIFY_CSS" \
	&& grep -Fq -- 'fill: #fff !important;' "$SPOTIFY_CSS" \
	&& grep -Fq 'border: 1px solid var(--gothangelsos-outline)' "$SPOTIFY_CSS" \
	&& good "Spotify has transparent glass with faint outlines" \
	|| bad "Spotify transparency or outlines are wrong"
grep -Fq '[data-testid="volume-bar"] .x-progressBar-progressBarBg' "$SPOTIFY_CSS" \
	&& grep -Fq -- '--spice-sidebar: #000000 !important;' "$SPOTIFY_CSS" \
	&& grep -Fq 'Keep this OPAQUE' "$SPOTIFY_CSS" \
	&& grep -Fq '[data-testid="volume-bar"] .x-progressBar-fillColor' "$SPOTIFY_CSS" \
	&& grep -Fq '.progress-bar__slider' "$SPOTIFY_CSS" \
	&& grep -Fq 'text-shadow: 0 1px 3px rgba(0, 0, 0, .95)' "$SPOTIFY_CSS" \
	&& grep -Fq '[data-testid="now-playing-widget-v2"]' "$SPOTIFY_CSS" \
	&& grep -Fq '[data-testid="now-playing-widget-v2-byline"]' "$SPOTIFY_CSS" \
	&& grep -Fq '.UPVhNYAxMWS9yVbPOwBw' "$SPOTIFY_CSS" \
	&& grep -Fq '.vZwhMFs89cs6IsGXj3Lw' "$SPOTIFY_CSS" \
	&& grep -Fq '.main-trackInfo-artists a:link' "$SPOTIFY_CSS" \
	&& grep -Fq '.Wav7VpTM84N1u68MDOru' "$SPOTIFY_CSS" \
	&& good "Spotify white song text (bottom-left + right panel) and visible white volume slider" \
	|| bad "Spotify title/artist text or volume slider still hidden"
grep -q 'PANEL_SIZE = 340' "$MUSIC" && grep -q 'set_default_size(PANEL_SIZE, PANEL_SIZE)' "$MUSIC" \
	&& good "music player is a compact square" || bad "music player size is wrong"
grep -q 'Gtk.DrawingArea' "$MUSIC" && grep -q 'class VinylVisualizer' "$MUSIC" \
	&& good "music player has a vinyl visualizer" || bad "music player lacks a vinyl visualizer"
grep -q 'self.surface' "$MUSIC" && grep -q 'set_art(path)' "$MUSIC" \
	&& good "vinyl label follows the cover art" || bad "vinyl label is not tied to the art"
grep -q 'def set_volume(value)' "$MUSIC" && grep -q 'set-sink-input-volume' "$MUSIC" \
	&& ! grep -q '@DEFAULT_AUDIO_SINK@' "$MUSIC" \
	&& good "volume changes Spotify streams only" || bad "volume changes the system sink"
grep -q 'gothangelsos-music-catcher' "$MUSIC" && grep -q 'button-press-event' "$MUSIC" \
	&& good "music dropdown dismisses on outside click" || bad "music dropdown has no outside-click dismiss"
grep -q 'for version in ("0.1", "1.0")' "$MUSIC" && grep -q 'GtkLayerShell.Edge.TOP, 100' "$MUSIC" \
	&& good "music uses layer-shell below the top bar" || bad "music fallback leaves an empty window"
grep -Fq 'class = "^(gothangelsos-music)$"' "$RICE/hypr/hyprland.lua" \
	&& good "music dropdown excluded from blur" || bad "music dropdown not excluded from blur"
grep -q 'gothangelsos-theme-1.0-r53.ebuild' "${GOTHANGELOSOS_ROOT}/scripts/30-rootfs.sh" \
	&& good "ISO pins theme r53" || bad "ISO still pins an older theme"
grep -q 'gtk-layer-shell\[introspection\]' \
	"${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/gothangelsos-theme-1.0-r53.ebuild" \
	&& good "theme requires layer-shell introspection" || bad "theme can install without introspection"

# 9. v1.034 identity and shipped guide
for f in branding/version branding/os-release branding/lsb-release branding/issue \
	config/make.conf overlay/profiles/default/linux/amd64/gothangelsos/make.defaults \
	overlay/profiles/default/linux/arm64/gothangelsos/make.defaults \
	overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-rice \
	overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-update \
	overlay/gothangelsos-theme/gothangelsos-theme/files/system/xdg/kcm-about-distrorc \
	installer/src/main.rs; do
	grep -q '1\.034' "${GOTHANGELOSOS_ROOT}/${f}" \
		&& good "v1.034 identity ${f}" || bad "stale version in ${f}"
done
grep -qF 'ANSI_COLOR="38;2;216;216;216"' "${GOTHANGELOSOS_ROOT}/branding/os-release" \
	&& good "greyscale ANSI_COLOR" || bad "ANSI_COLOR is not greyscale"
GUIDE="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/GOTHANGELOSOS-INFO.txt"
for pat in 'GothAngelsOS 1.034' 'WHAT CHANGED IN 1.034' 'gothangelsos-theme-1.0-r53' \
	'--binpkg-changed-deps=n' 'loginctl' 'per-core CPU' \
	'GOTHANGELOSOS_VERSION=1.034-Ashen'; do
	grep -qF -- "$pat" "$GUIDE" && good "guide: ${pat}" || bad "guide missing: ${pat}"
done
[[ -f "${GOTHANGELOSOS_ROOT}/docs/releases/v1.034.md" ]] \
	&& good "v1.034 release notes" || bad "missing docs/releases/v1.034.md"
NOTES="${GOTHANGELOSOS_ROOT}/docs/releases/v1.034.md"
grep -qF 'gothangelsos-1.034-Ashen-amd64.iso' "$NOTES" \
	&& good "v1.034 asset names" || bad "v1.034 notes have wrong asset names"
grep -qF 'cat gothangelsos-1.034-Ashen-amd64.iso.part-* > gothangelsos-1.034-Ashen-amd64.iso' "$NOTES" \
	&& good "v1.034 Linux reassembly command" || bad "v1.034 notes lack Linux reassembly"
grep -qF 'copy /b gothangelsos-1.034-Ashen-amd64.iso.part-* gothangelsos-1.034-Ashen-amd64.iso' "$NOTES" \
	&& good "v1.034 Windows reassembly command" || bad "v1.034 notes lack Windows reassembly"
for note in '### ✨ New features' \
	'Firefox XDG defaults' \
	'Automatic clock sync and region detection' \
	'Press `r` in the TUI or GUI' \
	'Spotify text mask' \
	'Discord popouts and indicators' \
	'idle update pill stays hidden' \
	'BetterSoundCloud artist fix' \
	'old product naming is gone'; do
	grep -qF -- "$note" "$NOTES" \
		&& good "release notes mention: ${note}" || bad "release notes missing: ${note}"
done
[[ -x "${GOTHANGELOSOS_ROOT}/scripts/release-iso.sh" ]] \
	&& good "ISO release helper present" || bad "missing scripts/release-iso.sh"
grep -qF 'GOTHANGELOSOS_VERSION_FULL' "${GOTHANGELOSOS_ROOT}/scripts/release-iso.sh" \
	&& good "release helper derives ISO name from branding" || bad "release helper hard-codes the ISO name"

# 9b. nothing that ships in the ISO may carry the old product name.
SHIPPED_SCOPE=(overlay branding config installer/src kernel scripts livecd docs README.md STATUS.md Makefile build.sh)
_OLD1="we""bos"
_OLD2="sa""nus"
if git -C "${GOTHANGELOSOS_ROOT}" grep -in -e "${_OLD1}" -e "${_OLD2}" -- "${SHIPPED_SCOPE[@]}" >/dev/null 2>&1; then
	bad "old product name in shipped/source files"
else
	good "no old product name in shipped/source files"
fi

# 10. power widget in both profiles, with safe mono migration
WAYBAR_DIR="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files"
for cfg in "${WAYBAR_DIR}/rice/waybar/config.jsonc" \
	"${WAYBAR_DIR}/dotfiles/mono/waybar/config.jsonc"; do
	grep -qF '"ipc": false' "$cfg" && good "waybar ipc off ${cfg##*/files/}" \
		|| bad "waybar ipc still on in ${cfg##*/files/}"
	grep -qF '"custom/power"' "$cfg" \
		&& good "power widget ${cfg##*/files/}" || bad "power widget missing in ${cfg##*/files/}"
	grep -qF '"format": "⏻"' "$cfg" \
		&& good "power glyph ${cfg##*/files/}" || bad "power glyph wrong in ${cfg##*/files/}"
	grep -qF 'Power — open session menu (reboot, shut down, suspend)' "$cfg" \
		&& good "power tooltip ${cfg##*/files/}" || bad "power tooltip wrong in ${cfg##*/files/}"
	grep -qF '"on-click": "wlogout"' "$cfg" \
		&& good "power click ${cfg##*/files/}" || bad "power click wrong in ${cfg##*/files/}"
done
for css in "${WAYBAR_DIR}/rice/waybar/style.css" \
	"${WAYBAR_DIR}/dotfiles/mono/waybar/style.css"; do
	grep -qF '#custom-power' "$css" \
		&& good "power styling ${css##*/files/}" || bad "power styling missing in ${css##*/files/}"
done
RICE_TOOL="${WAYBAR_DIR}/system/gothangelsos-rice"
grep -qF 'migrate_legacy_waybar()' "$RICE_TOOL" \
	&& good "legacy waybar migration defined" || bad "migrate_legacy_waybar missing"
grep -qF 'migrate_legacy_waybar "$home"' "$RICE_TOOL" \
	&& good "legacy waybar migration called" || bad "migration not applied"
grep -qF '2b3fc6c9c3f0d46bcebebdff9787054cf117e6cba2936505a19ba3de6e978081' "$RICE_TOOL" \
	&& good "known mono hash pinned" || bad "legacy mono hash missing"
grep -qF 'backup_once' "$RICE_TOOL" \
	&& good "legacy config backed up once" || bad "legacy backup missing"
grep -qF 'XDG_BROWSER_DESKTOP="firefox-bin.desktop"' "$RICE_TOOL" \
	&& good "Firefox XDG default defined" || bad "Firefox XDG default missing"
grep -qF 'install_xdg_defaults "$home" "$dry"' "$RICE_TOOL" \
	&& good "gothangelsos-rice applies XDG defaults" || bad "gothangelsos-rice does not apply XDG defaults"
grep -qF 'env -u BROWSER' "$RICE_TOOL" \
	&& good "XDG write bypasses BROWSER override" || bad "XDG write blocked by BROWSER"
grep -qF 'xdg-settings set default-web-browser' "$RICE_TOOL" \
	&& good "xdg-settings default browser restored" || bad "xdg-settings default browser missing"

# 11. lock screen and idle session fixes
HYPRLOCK="${WAYBAR_DIR}/rice/hypr/hyprlock.conf"
HYPRLIDLE="${WAYBAR_DIR}/rice/hypr/hypridle.conf"
grep -qF 'foreground="##7A7A7A"' "$HYPRLOCK" \
	&& good "escaped hyprlock colour" || bad "unescaped hyprlock colour"
if grep -Eq '^[[:space:]]*(grace|no_fade_in)[[:space:]]*=' "$HYPRLOCK"; then
	bad "obsolete hyprlock config key remains"
else good "hyprlock obsolete keys removed"; fi
grep -qF 'hyprlock --grace 0 --no-fade-in' "$HYPRLIDLE" \
	&& good "hyprlock CLI flags" || bad "hyprlock CLI flags missing"
grep -qF 'hl.dispatch(hl.dsp.dpms({ action = "off" }))' "$HYPRLIDLE" \
	&& good "Lua DPMS off" || bad "Lua DPMS off missing"
grep -qF 'hl.dispatch(hl.dsp.dpms({ action = "on" }))' "$HYPRLIDLE" \
	&& good "Lua DPMS on" || bad "Lua DPMS on missing"
grep -qF '/sys/class/backlight' "$HYPRLIDLE" \
	&& good "backlight guard present" || bad "backlight guard missing"
grep -qF 'brightnessctl -c backlight' "$HYPRLIDLE" \
	&& good "dim scoped to backlight" || bad "dim not scoped to backlight"
if grep -qF 'hyprctl dispatch dpms' "$HYPRLIDLE"; then
	bad "old dpms dispatch remains"
else good "old dpms dispatch gone"; fi

# 12. theme revision reaches installed machines
THEME="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/gothangelsos-theme-1.0-r53.ebuild"
[[ -f "$THEME" ]] && good "r53 theme ebuild" || bad "missing r53 theme ebuild"
grep -qF 'gui-libs/gtk-layer-shell[introspection]' "$THEME" \
	&& good "r53 ships layer-shell introspection" || bad "r53 lacks introspection dependency"
grep -qF 'THEME_EBUILD="gothangelsos-theme-1.0-r53.ebuild"' "${GOTHANGELOSOS_ROOT}/scripts/30-rootfs.sh" \
	&& good "rootfs pins r53" || bad "rootfs does not pin r53"
if grep -qF 'media-sound/cava' "$THEME"; then
	bad "r53 still depends on cava"
else good "r53 has no cava dependency"; fi
if grep -qF 'gothangelsos-visualizer' "$THEME"; then
	bad "r53 still installs gothangelsos-visualizer"
else good "r53 does not install gothangelsos-visualizer"; fi
if grep -qE '^media-sound/cava$' "${GOTHANGELOSOS_ROOT}/config/sets/desktop"; then
	bad "fresh installs still pull in cava"
else good "fresh installs omit cava"; fi
if grep -qF 'media-sound/cava' "${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-desktop/gothangelsos-desktop/gothangelsos-desktop-1.0.ebuild"; then
	bad "desktop metapackage still depends on cava"
else good "desktop metapackage omits cava"; fi

# 13. binary-first updater controls, without forbidden flags
UPDATER="${WAYBAR_DIR}/system/gothangelsos-update"
for pat in '--fast' '--fast-binpkg' '--strict-use' '--respect-use' '--buildpkg' \
	'--no-compile' '--binpkg-changed-deps=n' \
	'prefers prebuilt binaries; falls back to source' \
	'reboot with: loginctl reboot' 'archive/refs/heads/main.tar.gz' \
	'/etc/portage/sets/*' '/^net-im\/vesktop(-bin)?$/d'; do
	grep -qF -- "$pat" "$UPDATER" && good "updater: ${pat}" || bad "updater missing: ${pat}"
done
if grep -qE '^net-im/vesktop(-bin)?$' "${GOTHANGELOSOS_ROOT}/config/sets/desktop"; then
	bad "fresh installs still list retired Vesktop"
else good "fresh installs omit retired Vesktop"; fi
for f in "$UPDATER" "${GOTHANGELOSOS_ROOT}/config/make.conf"; do
	if grep -Eq -- '--binpkg-respect-use=n|--getbinpkgonly|(^|[[:space:]])-G([[:space:]]|$)|(^|[[:space:]])-K([[:space:]]|$)' "$f"; then
		bad "forbidden binary flag in ${f##*/}"
	else good "no forbidden binary flags in ${f##*/}"; fi
done

# 14. music/stats dropdown details
MUSIC="${WAYBAR_DIR}/system/gothangelsos-music"
STATS="${WAYBAR_DIR}/system/gothangelsos-stats"
for pat in 'PANEL_SIZE = 340' 'TOP_GAP = 100' \
	'for version in ("0.1", "1.0")' \
	'GtkLayerShell.set_namespace(window, "gothangelsos-music")' \
	'GtkLayerShell.set_layer(window, GtkLayerShell.Layer.OVERLAY)' \
	'gothangelsos-music-catcher' 'button-press-event' 'GaussianBlur(radius=2.5)' \
	'enhance(1.0)' 'background-size: cover' 'art_is_light(path)' \
	'class VinylVisualizer' 'box-shadow: none' \
	'def preview_at(self, x)' 'def on_volume(value)' \
	'title_label.set_line_wrap(True)' 'title_label.set_lines(2)' \
	'class FlatVolumeBar' 'THROTTLE = 0.05' '("position", "%.2f" % target)' \
	'run_quiet(["hyprctl", "seterror", "disable"])'; do
	grep -qF -- "$pat" "$MUSIC" && good "music: ${pat}" || bad "music missing: ${pat}"
done
for pat in 'for version in ("0.1", "1.0")' \
	'GtkLayerShell.set_layer(window, GtkLayerShell.Layer.OVERLAY)' \
	'GtkLayerShell.set_margin(window, GtkLayerShell.Edge.TOP, 100)' \
	'gothangelsos-stats-catcher' 'button-press-event' \
	'run_quiet(["hyprctl", "seterror", "disable"])' 'def ram_details' \
	'<small>c%d</small>'; do
	grep -qF -- "$pat" "$STATS" && good "stats: ${pat}" || bad "stats missing: ${pat}"
done
if [[ -e "${WAYBAR_DIR}/system/gothangelsos-visualizer" ]]; then
	bad "gothangelsos-visualizer helper still present"
else good "gothangelsos-visualizer helper removed"; fi
for cfg in "${WAYBAR_DIR}/rice/waybar/config.jsonc" \
	"${WAYBAR_DIR}/dotfiles/mono/waybar/config.jsonc"; do
	grep -qF '"custom/visualizer"' "$cfg" && bad "visualizer still in ${cfg##*/}" \
		|| good "visualizer absent from ${cfg##*/}"
	grep -qF '"modules-center": ["mpris"]' "$cfg" \
		&& good "music pill alone at centre in ${cfg##*/}" || bad "music pill not centred in ${cfg##*/}"
done
for css in "${WAYBAR_DIR}/rice/waybar/style.css" \
	"${WAYBAR_DIR}/dotfiles/mono/waybar/style.css"; do
	grep -qF 'custom-visualizer' "$css" && bad "visualizer CSS still in ${css##*/}" \
		|| good "visualizer CSS absent from ${css##*/}"
	grep -qF 'margin-right: 128px' "$css" && bad "old spectrum offset remains in ${css##*/}" \
		|| good "no spectrum offset in ${css##*/}"
done
if have python3; then
	PYTHONPYCACHEPREFIX="/tmp/opencode/gothangelsos-pycache-check" \
		python3 -m py_compile "$MUSIC" "$STATS" \
		&& good "music/stats python syntax" || bad "helper python syntax"
else bad "python3 not available to compile helpers"; fi

# 15. installer, manifest and build-tooling audit
APP="${GOTHANGELOSOS_ROOT}/installer/src/app.rs"
INSTALL="${GOTHANGELOSOS_ROOT}/installer/src/install.rs"
CFG="${GOTHANGELOSOS_ROOT}/installer/src/config.rs"
grep -qF '"Installing the bootloader"' "$APP" \
	&& good "bootloader phase present" || bad "bootloader phase missing"
grep -qF 'pub const INSTALL_STAGES: [&str; 13]' "$APP" \
	&& good "13 installer stages" || bad "installer stage list is not 13"
grep -qF 'Encryption::None' "$APP" \
	&& good "stage count follows encryption" || bad "stage count ignores encryption"
grep -qF '/etc/gothangelsos/gaming-not-installed.txt' "$INSTALL" \
	&& good "gaming-off marker" || bad "gaming-off marker missing"
grep -qF 'Steam (Flatpak fallback)' "$APP" \
	&& good "Steam extra label is honest" || bad "Steam extra label is stale"
grep -qF 'Steam as a Flatpak fallback' "$CFG" \
	&& good "Steam wording is honest" || bad "Steam wording still promises native install"
grep -qF 'Flatpak is enabled by default' "$INSTALL" \
	&& good "Flatpak Steam fallback recorded" || bad "Flatpak Steam fallback missing"

# 15b. clock sync and region defaults must be part of a fresh image.
MAIN="${GOTHANGELOSOS_ROOT}/installer/src/main.rs"
REGION="${GOTHANGELOSOS_ROOT}/installer/src/region.rs"
BASESET="${GOTHANGELOSOS_ROOT}/config/sets/base"
ROOTFS="${GOTHANGELOSOS_ROOT}/scripts/30-rootfs.sh"
grep -Fqx 'net-misc/chrony' "$BASESET" \
	&& good "base set installs chrony" || bad "base set is missing chrony"
grep -Fq '"chronyd",' "$INSTALL" \
	&& good "installed target enables chronyd" || bad "installer does not enable chronyd"
grep -Fq 'pool pool.ntp.org iburst' "$INSTALL" \
	&& grep -Fq 'pool pool.ntp.org iburst' "$ROOTFS" \
	&& good "live and installed targets get working chrony configs" \
	|| bad "chrony config missing from live or installed target"
grep -Fq 'rc-update add chronyd default' "$ROOTFS" \
	&& good "live ISO enables chronyd" || bad "live ISO clock sync not enabled"
grep -Fq 'emerge --quiet-build=y --noreplace net-misc/chrony' "$ROOTFS" \
	&& good "live image force-installs chrony" \
	|| bad "live image does not force-install chrony"
grep -Fq 'command -v chronyd >/dev/null 2>&1' "$ROOTFS" \
	&& grep -Fq 'test -e /etc/runlevels/default/chronyd' "$ROOTFS" \
	&& good "build asserts chronyd is installed and enabled" \
	|| bad "build does not assert chronyd is installed and enabled"
grep -Fq 'mod region;' "$MAIN" \
	&& good "installer includes region detection module" || bad "region module not compiled"
grep -Fq 'pub fn detect() -> RegionGuess' "$REGION" \
	&& good "timezone auto-detection present" || bad "timezone auto-detection missing"
grep -Fq 'ipapi.co/json/' "$REGION" \
	&& good "geolocation fallback present" || bad "geolocation fallback missing"
grep -Fq 'pub fn redetect_region' "$APP" \
	&& good "Region page can re-detect" || bad "Region re-detect missing"

manifest_bad=0
while IFS= read -r m; do
	if grep -E '^(EBUILD|MISC) ' "$m" \
		| grep -Ev ' BLAKE2B [0-9a-f]{128} SHA512 [0-9a-f]{128}$' >/dev/null; then
		bad "non-hex EBUILD/MISC digest in ${m#${GOTHANGELOSOS_ROOT}/}"
		manifest_bad=$((manifest_bad + 1))
	fi
done < <(find "${GOTHANGELOSOS_ROOT}/overlay" -name Manifest -print | sort)
((manifest_bad == 0)) && good "all Manifest digests hex"
fragment_stamp=1
for ebuild_file in "${GOTHANGELOSOS_ROOT}"/overlay/sys-kernel/gothangelsos-kernel/gothangelsos-kernel-*.ebuild; do
	[[ -e ${ebuild_file} ]] || continue
	grep -qF 'gothangelsos-fragment.sha256' "${ebuild_file}" || fragment_stamp=0
done
((fragment_stamp)) && good "kernel fragment stamp" || bad "kernel fragment stamp missing"
kernel_uri_ok=1
security_ok=1
for ebuild_file in \
	"${GOTHANGELOSOS_ROOT}"/overlay/sys-kernel/gothangelsos-kernel/gothangelsos-kernel-*.ebuild \
	"${GOTHANGELOSOS_ROOT}"/overlay/sys-kernel/gothangelsos-kernel-sources/gothangelsos-kernel-sources-*.ebuild; do
	[[ -e ${ebuild_file} ]] || continue
	grep -qF 'SRC_URI="${KERNEL_URI}"' "${ebuild_file}" || kernel_uri_ok=0
	grep -qF 'K_SECURITY_UNSUPPORTED' "${ebuild_file}" && security_ok=0
done
((kernel_uri_ok)) && good "kernel ebuilds use kernel-2 KERNEL_URI" \
	|| bad "kernel ebuilds bypass kernel-2 KERNEL_URI"
dist_ok=1
for m in \
	"${GOTHANGELOSOS_ROOT}/overlay/sys-kernel/gothangelsos-kernel/Manifest" \
	"${GOTHANGELOSOS_ROOT}/overlay/sys-kernel/gothangelsos-kernel-sources/Manifest"; do
	grep -qF 'DIST linux-6.12.tar.xz' "${m}" || dist_ok=0
	grep -qF 'DIST patch-6.12.119.xz' "${m}" || dist_ok=0
done
((dist_ok)) && good "kernel Manifests pin base tarball + 6.12.119 patch" \
	|| bad "kernel Manifests missing base tarball or 6.12.119 patch"
((security_ok)) && good "kernel ebuilds not marked security-unsupported" \
	|| bad "kernel ebuilds still mark K_SECURITY_UNSUPPORTED"
updater="${GOTHANGELOSOS_ROOT}/overlay/gothangelsos-theme/gothangelsos-theme/files/system/gothangelsos-update"
for pat in \
	'prepare_kernel_build_tree()' \
	'KERNEL_DIR=' \
	'emerge -1 --usepkg=n --getbinpkg=n x11-drivers/nvidia-drivers' \
	'dracut --force --kver' \
	'GRUB_DEFAULT=\"GothAngelsOS GNU/Linux, with Linux' ; do
	grep -qF -- "$pat" "$updater" \
		&& good "gothangelsos-update has ${pat}" || bad "gothangelsos-update missing: ${pat}"
done
grep -qF 'SKIP_KERNEL_CHECK=1' "$updater" \
	&& bad "gothangelsos-update sets SKIP_KERNEL_CHECK=1 (falls back to running kernel)" \
	|| good "gothangelsos-update does not set SKIP_KERNEL_CHECK=1"
grep -qF 'gothangelsos-fragment.sha256' "${GOTHANGELOSOS_ROOT}/scripts/20-kernel.sh" \
	&& good "kernel rebuild checks stamp" || bad "kernel rebuild ignores stamp"
grep -qF "compgen -G 'build/gothangelsos-*.iso'" "${GOTHANGELOSOS_ROOT}/setup-container-build.sh" \
	&& good "ISO glob uses compgen in setup-container-build.sh" \
	|| bad "invalid ISO glob test in setup-container-build.sh"
ISO_SCRIPT="${GOTHANGELOSOS_ROOT}/scripts/40-iso.sh"
for pat in 'name __pycache__ -prune' 'name '\''*.pyc'\'' -delete' \
	'gothangelsos-visualizer' '/etc/cava'; do
	grep -qF -- "$pat" "$ISO_SCRIPT" \
		&& good "ISO strips ${pat}" || bad "ISO cleanup missing: ${pat}"
done
if have cargo; then
	_cargo_target="${CARGO_TARGET_DIR:-${GOTHANGELOSOS_ROOT}/installer/target}"
	# Stale vendored build-script outputs can embed old absolute paths after rename/move.
	if [[ -z "${CARGO_TARGET_DIR:-}" ]] && grep -Rql '/installer/vendor/khronos_api' "${_cargo_target}/debug/build"/khronos_api* 2>/dev/null; then
		_cargo_target="$(mktemp -d "${TMPDIR:-/tmp}/gothangelsos-cargo-check.XXXXXX")"
	fi
	if (cd "${GOTHANGELOSOS_ROOT}/installer" && CARGO_TARGET_DIR="${_cargo_target}" RUSTC_WRAPPER= SCCACHE_DIR= SCCACHE_IDLE_TIMEOUT=0 cargo check --offline >/dev/null 2>&1); then
		good "installer cargo check --offline"
		[[ "${_cargo_target}" == /tmp/*gothangelsos-cargo-check* ]] && rm -rf "${_cargo_target}"
	else
		[[ "${_cargo_target}" == /tmp/*gothangelsos-cargo-check* ]] && rm -rf "${_cargo_target}"
		bad "installer cargo check failed"
	fi
else note skip "cargo not installed"; fi

step "check: ${fail} problem(s)"
exit "$((fail > 0))"
