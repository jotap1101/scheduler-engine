#!/bin/sh
set -e

cd /app

case "$APP_ENV" in
    local|staging|production) ;;
    *) echo "APP_ENV invalido: '$APP_ENV'" >&2; exit 1 ;;
esac

if [ "$APP_ENV" = "local" ] && [ ! -f vendor/autoload.php ]; then
    composer install --no-interaction --no-progress --prefer-dist
fi

mkdir -p storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs bootstrap/cache
chmod -R ug+rwX storage bootstrap/cache || true

if [ -z "$(printenv APP_KEY)" ]; then
    [ -f .env ] || { echo "APP_KEY vazia e .env ausente" >&2; exit 1; }
    php artisan key:generate --force --no-interaction
    APP_KEY="$(sed -n 's/^APP_KEY=//p' .env | head -n 1)"
    export APP_KEY
fi

php artisan config:clear --no-interaction

attempt=1
until php -r 'new PDO("pgsql:host=".getenv("DB_HOST").";port=".getenv("DB_PORT").";dbname=".getenv("DB_DATABASE"), getenv("DB_USERNAME"), getenv("DB_PASSWORD"), [PDO::ATTR_TIMEOUT => 3]);' >/dev/null 2>&1; do
    [ "$attempt" -lt 30 ] || { echo "banco indisponivel" >&2; exit 1; }
    attempt=$((attempt + 1))
    sleep 2
done

if [ "$RUN_MIGRATIONS" = "true" ]; then
    database_is_new="$(php -r '$pdo = new PDO("pgsql:host=".getenv("DB_HOST").";port=".getenv("DB_PORT").";dbname=".getenv("DB_DATABASE"), getenv("DB_USERNAME"), getenv("DB_PASSWORD")); echo $pdo->query("select to_regclass(".$pdo->quote("public.migrations").")")->fetchColumn() ? 0 : 1;')"

    php artisan migrate --force --isolated --no-interaction

    if [ "$RUN_SEEDERS" = "true" ] && [ "$database_is_new" = "1" ]; then
        php artisan db:seed --force --no-interaction
    fi
fi

if [ "$APP_ENV" = "local" ]; then
    php artisan optimize:clear --no-interaction
else
    php artisan config:cache --no-interaction
    php artisan route:cache --no-interaction
    php artisan view:cache --no-interaction
    php artisan event:cache --no-interaction
fi

exec "$@"
