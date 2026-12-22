FROM php:8.6-fpm-alpine@sha256:c4b07d9447585a52c9a8436ef86b416be68c9ba69cc6cfc174ad5a274be76499 AS base

WORKDIR /app

SHELL ["/bin/ash", "-o", "pipefail", "-c"]

RUN set -eux; \
    apk add --no-cache icu-libs libpq libzip oniguruma; \
    apk add --no-cache --virtual .ext-build-deps ${PHPIZE_DEPS} icu-dev libpq-dev libzip-dev oniguruma-dev; \
    docker-php-ext-install -j"$(nproc)" pdo_pgsql pcntl bcmath intl zip mbstring; \
    PHPREDIS_COMMIT=5b37edb9980cdfa61ac048fa4b858aab4a3a3d24; \
    PHPREDIS_SHA256=d7cd64ca02358a150e955d9d1d543061d4099538bb14b846e58d40e6315f7d04; \
    curl -fsSLo /tmp/phpredis.tar.gz "https://github.com/phpredis/phpredis/archive/${PHPREDIS_COMMIT}.tar.gz"; \
    echo "${PHPREDIS_SHA256}  /tmp/phpredis.tar.gz" | sha256sum -c -; \
    mkdir /tmp/phpredis; \
    tar -xzf /tmp/phpredis.tar.gz --strip-components=1 -C /tmp/phpredis; \
    cd /tmp/phpredis; \
    phpize; \
    ./configure --enable-redis; \
    make -j"$(nproc)"; \
    make install; \
    docker-php-ext-enable redis; \
    cd /; \
    rm -rf /tmp/phpredis /tmp/phpredis.tar.gz; \
    apk del --no-network .ext-build-deps; \
    php -r 'exit(extension_loaded("redis") ? 0 : 1);'

COPY --chmod=755 docker/entrypoint.sh /usr/local/bin/entrypoint.sh

RUN addgroup -g 1000 app \
    && adduser -D -u 1000 -G app app

EXPOSE 9000

HEALTHCHECK --interval=5s --timeout=3s --start-period=10s --retries=60 \
    CMD ["nc", "-z", "127.0.0.1", "9000"]

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["php-fpm"]

FROM base AS development

RUN curl -fsSLo /usr/local/bin/composer https://getcomposer.org/download/2.11.4/composer.phar \
    && echo "564e8ef1c09f08d3e3244b652e61379ee5153a8ea014debce0490ac9f81ec8de  /usr/local/bin/composer" | sha256sum -c - \
    && chmod +x /usr/local/bin/composer

RUN cp ${PHP_INI_DIR}/php.ini-development ${PHP_INI_DIR}/php.ini \
    && chown -R app:app /app

USER 1000:1000

FROM base AS staging

RUN cp ${PHP_INI_DIR}/php.ini-production ${PHP_INI_DIR}/php.ini

COPY composer.json composer.lock ./

RUN --mount=type=cache,target=/tmp/composer-cache \
    set -eux; \
    curl -fsSLo /tmp/composer https://getcomposer.org/download/2.11.4/composer.phar; \
    echo "564e8ef1c09f08d3e3244b652e61379ee5153a8ea014debce0490ac9f81ec8de  /tmp/composer" | sha256sum -c -; \
    chmod +x /tmp/composer; \
    COMPOSER_ALLOW_SUPERUSER=1 COMPOSER_CACHE_DIR=/tmp/composer-cache \
    /tmp/composer install --no-dev --no-interaction --no-progress --prefer-dist --no-scripts --no-autoloader; \
    rm -f /tmp/composer

COPY . .

RUN set -eux; \
    curl -fsSLo /tmp/composer https://getcomposer.org/download/2.11.4/composer.phar; \
    echo "564e8ef1c09f08d3e3244b652e61379ee5153a8ea014debce0490ac9f81ec8de  /tmp/composer" | sha256sum -c -; \
    chmod +x /tmp/composer; \
    mkdir -p bootstrap/cache storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs; \
    COMPOSER_ALLOW_SUPERUSER=1 /tmp/composer dump-autoload --no-dev --no-interaction --optimize --classmap-authoritative; \
    rm -f /tmp/composer; \
    chown -R app:app storage bootstrap/cache

USER 1000:1000

FROM staging AS production
