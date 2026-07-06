# Builds on top of the php-fpm production stage to add supervisord.
# Supervisor runs as root to manage worker processes, but all workers
# run as www-data (configured in laravel-worker.conf).

FROM ${APP_NAME}-php-fpm-base

USER root

RUN apt-get update && apt-get install -y --no-install-recommends \
        supervisor \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /var/log/supervisor \
    && chown -R www-data:www-data /var/log/supervisor \
    && chmod 750 /var/log/supervisor

COPY docker/production/supervisor/conf.d/laravel-worker.conf /etc/supervisor/conf.d/

CMD ["supervisord", "-n", "-c", "/etc/supervisor/supervisord.conf"]
