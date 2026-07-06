# ===========================================================================
# Stage 1 – Composer deps (only for Tailwind content-path scanning)
# ===========================================================================
FROM composer:2 AS vendor

WORKDIR /app

COPY composer.json composer.lock ./

RUN composer install --no-interaction --ignore-platform-reqs --no-scripts

# ===========================================================================
# Stage 2 – Build frontend assets (Vite / Tailwind / Vue)
# ===========================================================================
FROM node:20-alpine AS node-build

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm install

COPY vite.config.js tailwind.config.js postcss.config.js ./
COPY resources/ ./resources/

# Tailwind content paths reference vendor blade templates for class scanning
COPY --from=vendor /app/vendor/laravel/framework/src/Illuminate/Pagination/resources \
     ./vendor/laravel/framework/src/Illuminate/Pagination/resources

RUN npm run build

# ===========================================================================
# Stage 3 – Nginx (non-root, serves static + proxies PHP to php-fpm)
# ===========================================================================
FROM nginx:alpine

# Create a non-root user (member of gid 33 to read storage volume from php-fpm)
RUN addgroup -g 33 -S php-data \
    && addgroup -g 1001 -S appnginx \
    && adduser -u 1001 -S -G appnginx -s /sbin/nologin appnginx \
    && addgroup appnginx php-data \
    && mkdir -p /var/cache/nginx/client_temp \
                /var/cache/nginx/proxy_temp \
                /var/cache/nginx/fastcgi_temp \
                /var/cache/nginx/uwsgi_temp \
                /var/cache/nginx/scgi_temp \
                /var/run \
    && chown -R appnginx:appnginx /var/cache/nginx /var/run \
    && chmod -R 750 /var/cache/nginx \
    && touch /var/run/nginx.pid && chown appnginx:appnginx /var/run/nginx.pid

COPY docker/production/nginx/security.conf /etc/nginx/conf.d/00-security.conf
COPY docker/production/nginx/nginx.conf /etc/nginx/conf.d/default.conf
COPY --chmod=755 docker/production/nginx/entrypoint.sh /usr/local/bin/entrypoint

# Static files from the application's public/ directory
COPY --chown=appnginx:appnginx public/ /var/www/public/

# Compiled assets from Vite build (overlays on top of public/)
COPY --from=node-build --chown=appnginx:appnginx /app/public/build /var/www/public/build

# Symlink so nginx can serve user-uploaded files from the storage volume
RUN ln -s /var/www/storage/app/public /var/www/public/storage \
    && chown -R appnginx:appnginx /var/www/public \
    && chmod -R 750 /var/www/public

USER appnginx

ENTRYPOINT ["entrypoint"]
CMD ["nginx", "-g", "daemon off;"]
EXPOSE 8080
