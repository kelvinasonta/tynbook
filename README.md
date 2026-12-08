# Tynbook

Full-stack Docker setup for **Tynbook**, combining a React/Vite frontend, a Laravel backend, and MySQL 8.0.

## Project Structure

```text
.
├── backend/              # Laravel API (separate Git repo)
├── frontend/             # React + Vite SPA served by Nginx (separate Git repo)
├── docker-compose.yml    # Orchestrates db, backend, and frontend
└── .env                  # Root env vars used for docker-compose interpolation
```

## Services

| Service    | Stack                                  | Ports            |
| ---------- | -------------------------------------- | ---------------- |
| `frontend` | Node 20 build → Nginx 1.27 Alpine      | `80:80` (public) |
| `backend`  | PHP 8.5 FPM + Nginx (Alpine)           | `80` (internal)  |
| `db`       | MySQL 8.0                              | `3306` (internal)|

`frontend` proxies `/api/`, `/sanctum/`, and `/spa-auth/` to `http://backend:80`.

## Prerequisites

- Docker & Docker Compose

## Quick Start

### 1. Configure environment files

Create a `.env` file in the project root (used by `docker-compose.yml` to initialize MySQL):

```env
DB_DATABASE=tynbook
DB_USERNAME=tynbook_user
DB_PASSWORD=tynbook123
DB_ROOT_PASSWORD=root_secret_password
```

Ensure `backend/.env` has matching database credentials (`docker-compose.yml` sets `DB_HOST=db` automatically):

```env
DB_CONNECTION=mysql
DB_PORT=3306
DB_DATABASE=tynbook
DB_USERNAME=tynbook_user
DB_PASSWORD=tynbook123
```

### 2. Build and start containers

```bash
docker compose up -d --build
```

`backend` automatically caches config/routes/views and runs `php artisan migrate --force` on startup.

### 3. Grant multi-tenant database privileges (first-time setup)

Tynbook provisions a separate MySQL database per tenant. Grant `tynbook_user` permission to create and manage tenant databases:

```bash
docker compose exec db mysql -uroot -proot_secret_password -e "GRANT ALL PRIVILEGES ON *.* TO 'tynbook_user'@'%' WITH GRANT OPTION; FLUSH PRIVILEGES;"
```

*(Replace `root_secret_password` with your `DB_ROOT_PASSWORD` from the root `.env`.)*

### 4. Seed the database

```bash
docker compose exec backend php artisan db:seed --force
```

Default seeded accounts (from `backend/database/seeders/DatabaseSeeder.php`):
- **Super Admin:** `admin@collectng.ng` / `password`
- **Demo User:** `demo@collectng.ng` / `password`

Once running, open **http://localhost** in your browser.

## Useful Commands

```bash
# View container status
docker compose ps

# Follow logs
docker compose logs -f backend
docker compose logs -f frontend

# Run Artisan commands
docker compose exec backend php artisan migrate --force

# Pull latest changes from dev in both repos
git -C frontend pull origin dev
git -C backend pull origin dev

# Stop containers (keep DB data)
docker compose down

# Stop containers and wipe DB volume
docker compose down -v
```
