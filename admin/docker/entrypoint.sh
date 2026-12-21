#!/bin/sh
set -eu

# Ensure runtime writable directories exist and have proper ownership.
mkdir -p \
    /var/www/html/storage/app/public \
    /var/www/html/storage/framework/cache/data \
    /var/www/html/storage/framework/sessions \
    /var/www/html/storage/framework/testing \
    /var/www/html/storage/framework/views \
    /var/www/html/storage/logs \
    /var/www/html/bootstrap/cache

chown -R www-data:www-data /var/www/html/storage /var/www/html/bootstrap/cache

# Only warm Laravel/Filament caches when starting the web server process.
# One-off commands (e.g. `php artisan migrate`, `php artisan admin:ensure-schema`)
# execute directly without side effects.
if [ "${1:-}" = "/usr/bin/supervisord" ]; then
    if [ ! -L /var/www/html/public/storage ]; then
        su -s /bin/sh www-data -c "php /var/www/html/artisan storage:link --no-interaction" || true
    fi

    su -s /bin/sh www-data -c "php /var/www/html/artisan config:cache --no-interaction"
    su -s /bin/sh www-data -c "php /var/www/html/artisan route:cache --no-interaction"
    su -s /bin/sh www-data -c "php /var/www/html/artisan view:cache --no-interaction"
    su -s /bin/sh www-data -c "php /var/www/html/artisan filament:cache-components --no-interaction"
fi

exec "$@"
