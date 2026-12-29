#!/usr/bin/env bash
# A throwaway WooCommerce shop on http://127.0.0.1:8088 with this plugin in it. Sign in at /wp-admin as admin, local-admin.
#
#   shop.sh up      start it (about half a minute; the first time also downloads WordPress and WooCommerce)
#   shop.sh wp ...  run a wp command in it
#   shop.sh down    remove it, with everything in it
#
# It shares this machine's network, so it reaches a jwallet running here and jwallet reaches it.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
WOOCOMMERCE=${WOOCOMMERCE:-11.4.1}
IMAGES=${IMAGES:-mirror.gcr.io/library}
PORT=${PORT:-8088}
SITE=http://127.0.0.1:$PORT
DB=(-e WORDPRESS_DB_HOST=127.0.0.1:3399 -e WORDPRESS_DB_USER=root -e WORDPRESS_DB_PASSWORD=local -e WORDPRESS_DB_NAME=wp)

wp() {
  docker run --rm -i --user 33 --network host --volumes-from jwallet-woo -v "$here/test:/test:ro" -e HOME=/tmp "${DB[@]}" \
    "$IMAGES/wordpress:cli-php8.3" php -d memory_limit=512M /usr/local/bin/wp "$@"
}

down() {
  docker rm -fv jwallet-woo jwallet-woo-db >/dev/null 2>&1 || true
}

up() {
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}/jwallet-woo
  local zip=$cache/woocommerce-$WOOCOMMERCE.zip
  mkdir -p "$cache"
  [ -f "$zip" ] || { curl -fsSL -o "$zip.part" "https://github.com/woocommerce/woocommerce/releases/download/$WOOCOMMERCE/woocommerce.zip" && mv "$zip.part" "$zip"; }
  down
  docker run -d --name jwallet-woo-db --network host --tmpfs /var/lib/mysql -e MARIADB_ROOT_PASSWORD=local -e MARIADB_DATABASE=wp \
    "$IMAGES/mariadb:11.4" --port=3399 --bind-address=127.0.0.1 >/dev/null
  docker run -d --name jwallet-woo --network host "${DB[@]}" -e WORDPRESS_DEBUG=1 \
    -e WORDPRESS_CONFIG_EXTRA="define('WP_DEBUG_LOG', '/tmp/wp.log'); define('WP_DEBUG_DISPLAY', false); define('DISABLE_WP_CRON', true);" \
    -v "$here/jwallet-for-woocommerce:/var/www/html/wp-content/plugins/jwallet-for-woocommerce:ro" \
    "$IMAGES/wordpress:php8.3-apache" sh -c "sed -i 's/^Listen 80$/Listen 127.0.0.1:$PORT/' /etc/apache2/ports.conf; sed -i 's/:80>/:$PORT>/' /etc/apache2/sites-enabled/*.conf; exec docker-entrypoint.sh apache2-foreground" >/dev/null
  timeout 90 bash -c "until curl -so /dev/null $SITE/wp-login.php && docker exec jwallet-woo-db mariadb-admin ping -plocal -h127.0.0.1 -P3399 --silent; do sleep 1; done" >/dev/null
  docker cp -q "$zip" jwallet-woo:/tmp/woocommerce.zip
  docker exec jwallet-woo sh -c 'cp /tmp/woocommerce.zip /var/www/html/ && chown -R www-data /var/www/html/wp-content/plugins 2>/dev/null; chmod a+r /var/www/html/woocommerce.zip'
  wp core install --url="$SITE" --title="Moss & Thread" --admin_user=admin --admin_password=local-admin --admin_email=shop@example.com --skip-email --quiet
  wp plugin install /var/www/html/woocommerce.zip --activate --quiet 2>/dev/null
  wp eval-file /test/stock.php
  # For some seconds after its installation WooCommerce ends other commands early, without a word.
  for _ in $(seq 20); do
    wp plugin activate jwallet-for-woocommerce --quiet 2>/dev/null
    wp plugin is-active jwallet-for-woocommerce && break
    sleep 1
  done
  wp plugin is-active jwallet-for-woocommerce
  echo "The shop is open at $SITE"
}

case ${1:-} in
  up) up ;;
  down) down ;;
  wp) shift; wp "$@" ;;
  *) sed -n '2,8p' "$0"; exit 2 ;;
esac
