# ===========================================================================
# Stage 1 – PHP base with production extensions
# ===========================================================================
FROM php:8.4-fpm AS base

RUN apt-get update && apt-get install -y --no-install-recommends \
        libpng-dev \
        libjpeg62-turbo-dev \
        libfreetype6-dev \
        libwebp-dev \
        libzip-dev \
        libicu-dev \
        libldap2-dev \
        libxml2-dev \
        libonig-dev \
        libmagickwand-dev \
        libfcgi-bin \
        unzip \
    && docker-php-ext-configure gd \
        --with-freetype --with-jpeg --with-webp \
    && docker-php-ext-install -j"$(nproc)" \
        pdo_mysql \
        mysqli \
        gd \
        zip \
        bcmath \
        intl \
        ldap \
        soap \
        pcntl \
        exif \
        opcache \
    && pecl install imagick redis && docker-php-ext-enable imagick redis \
    && apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false \
    && rm -rf /var/lib/apt/lists/*

RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"

ADD --chmod=755 \
    https://raw.githubusercontent.com/renatomefi/php-fpm-healthcheck/master/php-fpm-healthcheck \
    /usr/local/bin/php-fpm-healthcheck

# ===========================================================================
# Stage 2 – Composer install on same PHP as production
# ===========================================================================
FROM base AS vendor

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /app

COPY . .

RUN composer install

# ===========================================================================
# Stage 3 – Production (PHP-FPM)
#
# Security: app code owned by root:www-data (read-only to worker).
# Only storage/ and bootstrap/cache/ are writable by www-data.
# ===========================================================================
FROM base AS production

WORKDIR /var/www

COPY --from=vendor /app ./

COPY docker/common/php-fpm/conf.d/20-status-path.conf /usr/local/etc/php-fpm.d/zz-status.conf
COPY --chmod=755 docker/production/php-fpm/entrypoint.sh /usr/local/bin/entrypoint

RUN mkdir -p storage/framework/{sessions,views,cache/data} \
              storage/logs \
              storage/app/public \
              bootstrap/cache \
    && mkdir -p .build-cache \
    && cp bootstrap/cache/packages.php .build-cache/packages.php 2>/dev/null || true \
    && chown -R root:www-data /var/www \
    && chmod -R 750 /var/www \
    && chown -R www-data:www-data storage bootstrap/cache \
    && chmod -R 770 storage bootstrap/cache \
    && find /var/www -type f -name '*.php' -exec chmod 640 {} +

ENTRYPOINT ["entrypoint"]
CMD ["php-fpm"]

# ===========================================================================
# Stage 4 – CLI (artisan / migrations / tinker)
# ===========================================================================
FROM base AS cli

WORKDIR /var/www

COPY --from=vendor /app ./
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

RUN mkdir -p storage/framework/{sessions,views,cache/data} \
              storage/logs \
              storage/app/public \
              bootstrap/cache \
    && chown -R root:www-data /var/www \
    && chmod -R 750 /var/www \
    && chown -R www-data:www-data storage bootstrap/cache \
    && chmod -R 770 storage bootstrap/cache \
    && find /var/www -type f -name '*.php' -exec chmod 640 {} +

USER www-data

CMD ["bash"]
