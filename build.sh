#!/bin/bash

set -euo pipefail

: "${GPGKEY:?Set GPGKEY to the key id used to sign the repo}"
OUT_DIR=$(realpath -m "${OUT_DIR:-./repo}")
REPO_NAME=${REPO_NAME:-runit-parabola}
ARTIX_CONF=${ARTIX_CONF:-/etc/pacman.conf}
PARABOLA_CONF=${PARABOLA_CONF:-}
EXTRA_PKGS=${EXTRA_PKGS:-}
OPENRC_VERSION=${OPENRC_VERSION:-}

# Free-license allowlist
LICENSE_OK='^(GPL|LGPL|AGPL|BSD|MIT|ISC|Apache|MPL|CC0|custom:(BSD|MIT|ISC)|PublicDomain|Unlicense|unknown$)'

WORK_DIR=$(mktemp -d)
DB_DIR="$WORK_DIR/db"
CACHE_DIR="$WORK_DIR/cache"
STAGE_DIR="$WORK_DIR/stage"
trap 'sudo rm -rf "$WORK_DIR"' EXIT
mkdir -p "$DB_DIR" "$CACHE_DIR" "$STAGE_DIR"

PACMAN=(pacman --config "$ARTIX_CONF" --dbpath "$DB_DIR" --cachedir "$CACHE_DIR" --logfile /dev/null)

echo "==> Syncing private Artix databases"
ln -s /var/lib/pacman/local "$DB_DIR/local" # reuse host local db (read only use)
sudo "${PACMAN[@]}" -Sy

echo "==> Selecting packages"
mapfile -t pkgs < <(
{ echo runit
	echo runit-rc
	echo artix-cgroups
	"${PACMAN[@]}" -Slq | grep -- '-runit$' || true
	for p in $EXTRA_PKGS; do echo "$p"; done
} | sort -u
)

printf '    %s\n' "${pkgs[@]}"

echo "==> Downloading (no dependencies, signatures verified by pacman)"
sudo "${PACMAN[@]}" -Sw -dd --noconfirm "${pkgs[@]}"
sudo chown -R "$USER" "$WORK_DIR"

echo "==> Checking licenses"
skipped=()
for f in "$CACHE_DIR"/*.pkg.tar.*; do
	[[ $f == *.sig ]] && continue
	name=$(bsdtar -xOf "$f" .PKGINFO | awk -F' = ' '$1=="pkgname"{print $2}')
	mapfile -t lics < <(bsdtar -xOf "$f" .PKGINFO | awk -F' = ' '$1=="license"{print $2}')

	[[ ${#lics[@]} -eq 0 ]] && lics=(unknown)
	ok=1

	for l in "${lics[@]}"; do
		grep -qiE "$LICENSE_OK" <<<"$l" || ok=0
	done

	if (( ok )); then
		cp "$f" "$STAGE_DIR/"
	else
		skipped+=("$name (${lics[*]})")
	fi
done


if ((${#skipped[@]})); then
	echo "!! Skipped (license needs manual review):"
	printf '     %s\n' "${skipped[@]}"
fi

if [[ -n $PARABOLA_CONF ]]; then
	echo "==> Checking dependencies against Parabola repos"
	PDB="$WORK_DIR/pdb"; mkdir -p "$PDB"
	ln -s /var/lib/pacman/local "$PDB/local"
	sudo pacman --config "$PARABOLA_CONF" --dbpath "$PDB" --logfile /dev/null -Sy >/dev/null
	sudo chown -R "$USER" "$PDB"
	for f in "$STAGE_DIR"/*.pkg.tar.*; do
		name=$(bsdtar -xOf "$f" .PKGINFO | awk -F' = ' '$1=="pkgname"{print $2}')
		bsdtar -xOf "$f" .PKGINFO | awk -F' = ' '$1=="depend"{print $2}' | while read -r dep; do
			d=${dep%%[<>=]*}
			[[ $d == runit || $d == runit-rc || $d == openrc ]] && continue # ours
			pacman --config "$PARABOLA_CONF" --dbpath "$PDB" -T "$d" >/dev/null 2>&1 && continue  # installed
			pacman --config "$PARABOLA_CONF" --dbpath "$PDB" -Sp -dd --print-format %n "$d" >/dev/null 2>&1 \
				|| echo "!! $name depends on '$d', not found in Parabola"
		done
	done
fi

echo "==> Building openrc-dummy"
BUILD_DIR="$WORK_DIR/openrc-dummy"; mkdir -p "$BUILD_DIR"
PROV="'openrc'"
[[ -n $OPENRC_VERSION ]] && PROV="'openrc=$OPENRC_VERSION'"
cat > "$BUILD_DIR/PKGBUILD" <<EOF
pkgname=openrc-dummy
pkgver=1
pkgrel=3
pkgdesc='Satisfies openrc dependencies and makes openrc-init point to runit-init'
arch=('any')
license=('CC0')
depends=('runit')
provides=($PROV)
conflicts=('openrc')
replaces=('openrc')
package() {
	install -d "\$pkgdir/usr/bin"
	ln -s runit-init "\$pkgdir/usr/bin/openrc-init"
}
EOF
( cd "$BUILD_DIR" && PKGDEST="$STAGE_DIR" PKGEXT='.pkg.tar.zst' makepkg -f --nodeps )
compgen -G "$STAGE_DIR/openrc-dummy-*.pkg.tar.zst" >/dev/null || { echo "openrc-dummy not built"; exit 1; }

echo "==> Assembling repo in $OUT_DIR"
mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/*.pkg.tar.* "$OUT_DIR"/"$REPO_NAME".db* "$OUT_DIR"/"$REPO_NAME".files*
cp "$STAGE_DIR"/*.pkg.tar.* "$OUT_DIR/"
cd "$OUT_DIR"

for f in *.pkg.tar.*; do
	[[ $f == *.sig ]] && continue
	[[ -f $f.sig ]] || gpg --batch --yes -u "$GPGKEY" --detach-sign --output "$f.sig" "$f"
done

repo-add --sign --key "$GPGKEY" "$REPO_NAME.db.tar.gz" $(ls *.pkg.tar.* | grep -v '\.sig$')

# Web host Pages does not follow symlinks, replace them with real copies
for l in "$REPO_NAME".db "$REPO_NAME".files "$REPO_NAME".db.sig "$REPO_NAME".files.sig; do
	[[ -L $l ]] && cp --remove-destination -L "$(readlink -f "$l")" "$l"
done

gpg --armor --export "$GPGKEY" > "$OUT_DIR/$REPO_NAME.gpg"
FPR=$(gpg --with-colons --fingerprint "$GPGKEY" | awk -F: '/^fpr/{print $10; exit}')

echo "==> Done. Repo is: $OUT_DIR"
echo "    Users add to pacman.conf:"
echo "      [$REPO_NAME]"
echo "      SigLevel = Required DatabaseOptional"
echo "      Server = https://$USER.github.io/$REPO_NAME"
echo "    First trust the signing key:"
echo "      curl -LO https://$USER.github.io/$REPO_NAME/$REPO_NAME.gpg"
echo "      sudo pacman-key --add $REPO_NAME.gpg"
echo "      sudo pacman-key --lsign-key $FPR"