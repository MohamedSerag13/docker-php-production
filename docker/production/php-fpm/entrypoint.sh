#!/bin/sh
set -e

# tmpfs mounts (bootstrap/cache) arrive owned by root.
chown -R www-data:www-data /var/www/bootstrap/cache /var/www/storage

# Restore packages.php from build (tmpfs wipes it on start)
if [ -f /var/www/.build-cache/packages.php ]; then
    cp /var/www/.build-cache/packages.php /var/www/bootstrap/cache/packages.php
    chown www-data:www-data /var/www/bootstrap/cache/packages.php
fi

exec "$@"
