FROM php:8.5-fpm-alpine3.25

ENV MUSL_LOCPATH="/usr/share/i18n/locales/musl"

COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer

RUN apk add --no-cache \
    bash \
    curl \
    ca-certificates \
    openssl \
    tzdata \
    openntpd \
    supervisor \
    apache2 \
    apache2-proxy \
    apache2-ssl \
    gettext \
    gettext-libs \
    icu-libs \
    musl-locales \
    musl-locales-lang \
    icu-data-full \
    wget

RUN set -eux; \
    apk add --no-cache --virtual .build-deps \
        $PHPIZE_DEPS \
        gettext-dev \
        icu-dev \
    ; \
    docker-php-ext-install -j"$(nproc)" \
        gettext \
        intl \
    ; \
    apk del .build-deps; \
    rm -rf /tmp/* /var/cache/apk/*

RUN cd "$MUSL_LOCPATH" \
    && for i in *.UTF-8; do \
        [ -e "$i" ] || continue; \
        cp -a "$i" "${i%%.UTF-8}"; \
    done

RUN mkdir -p \
    /etc/apache2/sites-available/ \
    /var/log/apache2/ \
    /etc/apache2/ssl/ \
    /run/supervisord/ \
    /var/log/php/ \
    /etc/docker-httpd/ \
    /run/apache2/

COPY /.docker/000-default.conf /etc/apache2/sites-available/000-default.conf
COPY /.docker/php-overrides.ini /usr/local/etc/php/conf.d/99-overrides.ini
COPY /.docker/supervisord.conf /etc/supervisord.conf
COPY /.docker/ssl.conf /etc/apache2/conf.d/ssl.conf
COPY /.docker/start.sh /etc/docker-httpd/start.sh
COPY /.docker/fpm-pool.conf /usr/local/etc/php-fpm.d/zz-custom.conf

RUN chmod +x /etc/docker-httpd/start.sh

RUN set -eux; \
    sed -i \
        -e 's/#LoadModule[[:space:]]*rewrite_module/LoadModule rewrite_module/' \
        -e 's/#LoadModule[[:space:]]*session_module/LoadModule session_module/' \
        -e 's/#LoadModule[[:space:]]*session_cookie_module/LoadModule session_cookie_module/' \
        -e 's/#LoadModule[[:space:]]*session_crypto_module/LoadModule session_crypto_module/' \
        -e 's/#LoadModule[[:space:]]*deflate_module/LoadModule deflate_module/' \
        -e 's|ErrorLog logs/error.log|ErrorLog /dev/stderr|' \
        -e 's|ErrorLog logs/ssl_error.log|ErrorLog /dev/stderr|' \
        -e 's|CustomLog logs/access.log|CustomLog /dev/stdout|' \
        -e 's/#LoadModule[[:space:]]*remoteip_module/LoadModule remoteip_module/' \
        -e 's/#LoadModule[[:space:]]*logio_module/LoadModule logio_module/' \
        -e 's/LoadModule[[:space:]]*mpm_prefork_module/#LoadModule mpm_prefork_module/' \
        -e 's/#LoadModule[[:space:]]*mpm_event_module/LoadModule mpm_event_module/' \
        /etc/apache2/httpd.conf; \
    echo "IncludeOptional /etc/apache2/sites-available/*.conf" \
        >> /etc/apache2/httpd.conf; \
    printf '%s\n' \
        '<FilesMatch \.php$>' \
        '    SetHandler "proxy:fcgi://127.0.0.1:9000"' \
        '    ProxyErrorOverride on' \
        '</FilesMatch>' \
        >> /etc/apache2/httpd.conf; \
    echo 'LogFormat "%v:%p %h %l %u %t \"%r\" %>s %O \"%{Referer}i\" \"%{User-Agent}i\"" vhost_combined' \
        >> /etc/apache2/httpd.conf

RUN set -eux; \
    touch \
        /var/log/apache2/error.log \
        /var/log/php/error.log \
        /var/log/php/php-error.log; \
    chown -R apache:apache \
        /run/apache2/ \
        /run/supervisord/ \
        /var/log/apache2/ \
        /etc/apache2/ssl/ \
        /var/log/php/; \
    chmod -R 770 \
        /run/apache2/ \
        /run/supervisord/ \
        /var/log/apache2/; \
    chmod -R 750 /etc/apache2/ssl/

RUN mkdir -p /var/www/hacklol-modifier

COPY www/ /var/www/hacklol-modifier/

RUN chown -R apache:apache /var/www/hacklol-modifier/

RUN cd /var/www/hacklol-modifier/hacklol-modifier/page_loader \
    && rm -rf vendor \
    && composer install --no-dev --optimize-autoloader

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -q --no-cache --spider http://localhost/ || exit 1

ENTRYPOINT ["/etc/docker-httpd/start.sh"]