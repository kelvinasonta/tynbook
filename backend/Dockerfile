## Base Image
FROM php:8.5-fpm-alpine

## Installation
RUN apk add --no-cache \
    bash \
    nginx \
    git \
    unzip \
    icu-dev \
    freetype-dev \
    libzip-dev \
    oniguruma-dev \
    libjpeg-turbo-dev \
    libpng-dev \
    libwebp-dev \
    curl \
    && apk add --no-cache --virtual .build-deps $PHPIZE_DEPS linux-headers \
    && pecl install redis \
    && docker-php-ext-enable redis \
    && apk del .build-deps \
    && docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp \
    && docker-php-ext-install -j"$(nproc)" pdo pdo_mysql intl zip gd pcntl


## Install Composer from Docker Image
COPY --from=composer:2.8 /usr/bin/composer /usr/bin/composer

## Set Workdir in Container
WORKDIR /var/www/html

## Copy Composer files from Host to Container
COPY composer.json composer.lock ./

## Install Dependencies and Optimize Autoloader
RUN composer install --no-dev --optimize-autoloader --no-scripts

## Copy Application Code
COPY . .

## Create Storage Directories
RUN mkdir -p storage/framework/cache/data \
    storage/framework/sessions \
    storage/framework/views \
    storage/logs \
    storage/app/public \
    bootstrap/cache \
    /run/nginx \
    && chown -R www-data:www-data storage bootstrap/cache \
    && chmod +x docker/entrypoint.sh

COPY docker/nginx.conf /etc/nginx/http.d/default.conf

EXPOSE 80

ENTRYPOINT ["/var/www/html/docker/entrypoint.sh"]



