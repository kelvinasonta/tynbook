#!/bin/bash

# Install Dependencies and Optimize Autoloader
composer install --no-dev --optimize-autoloader --no-scripts

# Create Storage Directories
mkdir -p storage/framework/cache/data \
storage/framework/sessions \
storage/framework/views \
storage/logs \
storage/app/public \
bootstrap/cache \
/run/nginx \
&& chown -R www-data:www-data storage bootstrap/cache \
&& chmod +x docker/entrypoint.sh

php artisan config:cache
php artisan route:cache
php artisan view:cache
php artisan migrate --force
php artisan db:seed --force || true

chown -R www-data:www-data storage bootstrap/cache

# Copy Nginx Configuration
cp docker/nginx.conf /etc/nginx/http.d/default.conf

# Start PHP-FPM and Nginx
php-fpm -D
exec nginx -g 'daemon off;'