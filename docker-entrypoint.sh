#!/usr/bin/env sh
set -eu

cd /var/www/html

# Ensure .env file exists without overriding container environment variables
touch .env

# Configure Apache to listen on Render's PORT (default 10000)
PORT="${PORT:-10000}"
printf "Listen %s\n" "$PORT" > /etc/apache2/ports.conf
sed -ri "s/<VirtualHost \*:[0-9]+>/<VirtualHost *:${PORT}>/" /etc/apache2/sites-available/000-default.conf

# Use Render's external URL as APP_URL when not explicitly set
if [ -z "${APP_URL:-}" ] && [ -n "${RENDER_EXTERNAL_URL:-}" ]; then
    export APP_URL="$RENDER_EXTERNAL_URL"
fi

# Ensure APP_KEY is a valid 32-byte Laravel encryption key
APP_KEY="$(php -r '
    $k = getenv("APP_KEY") ?: "";
    if (str_starts_with($k, "base64:")) {
        $d = base64_decode(substr($k, 7), true);
        echo ($d !== false && strlen($d) === 32)
            ? $k
            : "base64:" . base64_encode(hash("sha256", $k, true));
    } elseif (strlen($k) === 32) {
        echo $k;
    } else {
        $seed = $k !== "" ? $k : (getenv("RENDER_SERVICE_ID") ?: bin2hex(random_bytes(16)));
        echo "base64:" . base64_encode(hash("sha256", $seed, true));
    }
')"
export APP_KEY

# Ensure JWT_SECRET is set
if [ -z "${JWT_SECRET:-}" ]; then
    JWT_SECRET="$(php -r 'echo bin2hex(random_bytes(32));')"
    export JWT_SECRET
fi

# Prepare storage & SQLite database if using sqlite
mkdir -p storage/app/public storage/framework/cache storage/framework/sessions storage/framework/views storage/logs database

if [ "${DB_CONNECTION:-sqlite}" = "sqlite" ]; then
    DB_PATH="${DB_DATABASE:-/var/www/html/database/database.sqlite}"
    export DB_DATABASE="$DB_PATH"
    mkdir -p "$(dirname "$DB_PATH")"
    touch "$DB_PATH"
fi

chown -R www-data:www-data storage bootstrap/cache database

# Create public/storage symlink, run migrations, and warm caches
php artisan storage:link --force || true
php artisan migrate --force
php artisan config:cache
php artisan view:cache

exec apache2-foreground
