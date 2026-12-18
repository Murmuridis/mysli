#!/bin/sh
# Выкладывает веб-версию МурДень на обычный хостинг (Sprinthost и т.п.).
# Страница сама берёт свежий выпуск с GitHub, поэтому запускать скрипт
# нужно один раз (и после изменений самой страницы).
#
#   DEST — куда класть (по умолчанию ~/domains/murmuridis.ru/public_html/den)
#   Пароль: хеш в ~/.murden_auth.json (создаётся при первой выкладке, меняется из приложения).
set -e
DEST="${DEST:-$HOME/domains/murmuridis.ru/public_html/den}"
TMP="$HOME/tmp/murden-$$"
mkdir -p "$TMP" "$DEST"
wget -qO- https://codeload.github.com/Murmuridis/mysli/tar.gz/refs/heads/main | tar xz -C "$TMP"
SRC=$(ls -d "$TMP"/mysli-*/site | head -1)
cp -R "$SRC"/. "$DEST"/
rm -rf "$DEST/data" "$DEST/_headers"
echo "window.MURDEN_DATA = 'https://raw.githubusercontent.com/Murmuridis/mysli/main/briefing/';" > "$DEST/config.js"
# вход через страницу с паролем (cookie на год) — работает и на iOS «на экране Домой»
HOSTING=$(ls -d "$TMP"/mysli-*/hosting | head -1)
cp "$HOSTING"/*.php "$DEST"/
AUTH="$HOME/.murden_auth.json"
cat > "$DEST/conf.php" <<EOF
<?php return ['auth' => '$AUTH'];
EOF
cat > "$DEST/.htaccess" <<EOF
Options -Indexes
DirectoryIndex index.php
<FilesMatch "^(index\\.html|lib\\.php|conf\\.php)$">
  Require all denied
</FilesMatch>
EOF
# пароль создаём только один раз; дальше его меняют из приложения
# файл с прошлой выкладки с хешем $2b$ (старый PHP его не читает) — создаём заново
grep -q '\$2b\$' "$AUTH" 2>/dev/null && rm -f "$AUTH"
if [ ! -s "$AUTH" ]; then
  SECRET=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
  printf '{"hash":"%s","secret":"%s"}' '$2y$10$W/NYqykd5QFBIlimR4ov4.q8lCCIBYWqheawalwfwNkOJ8X6QODxi' "$SECRET" > "$AUTH"
  chmod 600 "$AUTH"
fi
rm -rf "$TMP"
date > "$DEST/.deployed"
echo "МурДень выложен в $DEST"
