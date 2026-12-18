#!/bin/sh
# Выкладывает веб-версию МурДень на обычный хостинг (Sprinthost и т.п.).
# Страница сама берёт свежий выпуск с GitHub, поэтому запускать скрипт
# нужно один раз (и после изменений самой страницы).
#
#   DEST — куда класть (по умолчанию ~/domains/murmuridis.ru/public_html/den)
#   Пароль на страницу: файл ~/.murden_htpasswd (создаётся отдельно).
set -e
DEST="${DEST:-$HOME/domains/murmuridis.ru/public_html/den}"
TMP="$HOME/tmp/murden-$$"
mkdir -p "$TMP" "$DEST"
wget -qO- https://codeload.github.com/Murmuridis/mysli/tar.gz/refs/heads/main | tar xz -C "$TMP"
SRC=$(ls -d "$TMP"/mysli-*/site | head -1)
cp -R "$SRC"/. "$DEST"/
rm -rf "$DEST/data" "$DEST/_headers"
echo "window.MURDEN_DATA = 'https://raw.githubusercontent.com/Murmuridis/mysli/main/briefing/';" > "$DEST/config.js"
cat > "$DEST/.htaccess" <<EOF
Options -Indexes
AuthType Basic
AuthName "MurDen"
AuthUserFile $HOME/.murden_htpasswd
Require valid-user
EOF
rm -rf "$TMP"
date > "$DEST/.deployed"
echo "МурДень выложен в $DEST"
