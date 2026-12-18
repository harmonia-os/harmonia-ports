fetch_verify_unpack() {
  for entry in $source; do
    if [[ "$entry" == *"::"* ]]; then
      fname="${entry%%::*}"
      url="${entry#*::}"
    else
      url="$entry"
      fname="${entry##*/}"
    fi
    if [[ "$url" == git+* ]]; then
      cfile="$SRCDEST/${fname%.tar}-$(printf '%s' "$url" | sha1sum | cut -c1-10).tar"
      if [ ! -f "$cfile" ]; then
        frag="${url#*#}"; repo="${url%%#*}"; repo="${repo#git+}"
        commit=$(sed -n 's/.*commit=\([0-9a-f]*\).*/\1/p' <<<"$frag")
        paths=$(sed -n 's/.*path=\([^&]*\).*/\1/p' <<<"$frag" | tr ',' ' ')
        [ -n "$commit" ] || { echo "git source without commit: $entry" >&2; exit 1; }
        gtmp="$WORKDIR.git"
        rm -rf "$gtmp"; git init -q "$gtmp"
        echo "Fetching $repo@$commit..."
        git -C "$gtmp" fetch -q --depth 1 --filter=blob:none "$repo" "$commit"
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

  if [ -n "$(printf %s "${sha512sums:-}" | tr -d "[:space:]")" ]; then
    echo ">>> $pkgname: checking sha512sums"
    (cd "$srcdir" && printf '%s\n' "$sha512sums" | sed '/^[[:space:]]*$/d' | sha512sum -c -)
  fi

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
