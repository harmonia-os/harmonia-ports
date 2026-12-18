# Shared helpers for build-pkg.sh and build-host-pkg.sh.
# Expects: $source, $sha512sums, $SRCDEST, $srcdir, $WORKDIR, $PKG_DIR.

fetch_verify_unpack() {
  # Fetch sources (supports Alpine filename::url syntax)
  for entry in $source; do
    if [[ "$entry" == *"::"* ]]; then
      fname="${entry%%::*}"
      url="${entry#*::}"
    else
      url="$entry"
      fname="${entry##*/}"
    fi
    if [[ "$url" == git+* ]]; then
      # name.tar::git+URL#commit=SHA[&path=dir1,dir2]
      # Deterministic snapshot: `git archive` of a pinned commit, uncompressed.
      # Cache key includes the URL hash so different path subsets never collide.
      cfile="$SRCDEST/${fname%.tar}-$(printf '%s' "$url" | sha1sum | cut -c1-10).tar"
      if [ ! -f "$cfile" ]; then
        frag="${url#*#}"; repo="${url%%#*}"; repo="${repo#git+}"
        commit=$(sed -n 's/.*commit=\([0-9a-f]*\).*/\1/p' <<<"$frag")
        paths=$(sed -n 's/.*path=\([^&]*\).*/\1/p' <<<"$frag" | tr ',' ' ')
        [ -n "$commit" ] || { echo "git source without commit: $entry" >&2; exit 1; }
        gtmp="$WORKDIR.git"
        rm -rf "$gtmp"; git init -q "$gtmp"
        echo "Fetching $repo@$commit..."
        git -C "$gtmp" fetch -q --depth 1 "$repo" "$commit"
        # shellcheck disable=SC2086
        git -C "$gtmp" archive --format=tar --prefix="${fname%.tar}/" "$commit" $paths > "$cfile.tmp"
        rm -rf "$gtmp"
        mv "$cfile.tmp" "$cfile"
      fi
      ln -sf "$cfile" "$srcdir/$fname"
    elif [[ "$url" == http://* || "$url" == https://* ]]; then
      if [ ! -f "$SRCDEST/$fname" ]; then
        echo "Fetching $url..."
        curl -fSL "$url" -o "$SRCDEST/$fname.tmp"
        mv "$SRCDEST/$fname.tmp" "$SRCDEST/$fname"
      fi
      ln -sf "$SRCDEST/$fname" "$srcdir/$fname"
    else
      cp -a "$PKG_DIR/$entry" "$srcdir/"
    fi
  done

  # Verify sha512sums (Alpine abuild style)
  if [ -n "${sha512sums:-}" ]; then
    echo ">>> $pkgname: checking sha512sums"
    (cd "$srcdir" && printf '%s\n' "$sha512sums" | sed '/^[[:space:]]*$/d' | sha512sum -c -)
  fi

  # Unpack source archives
  for entry in $source; do
    fname="${entry%%::*}"
    fname="${fname##*/}"
    case "$fname" in
      *.tar.gz|*.tgz) tar -xzf "$srcdir/$fname" -C "$srcdir" ;;
      *.tar.xz) tar -xJf "$srcdir/$fname" -C "$srcdir" ;;
      *.tar.bz2) tar -xjf "$srcdir/$fname" -C "$srcdir" ;;
      *.tar) tar -xf "$srcdir/$fname" -C "$srcdir" ;;
    esac
  done
}
