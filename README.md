# Tynbook — Containerized Full-Stack Application

A containerized three-tier web application built with **React**, **Laravel**, and **MySQL 8.0**, orchestrated via Docker Compose with multi-stage builds, private network isolation, and single-domain reverse proxying.

> **Architecture Blueprint:** See [PHASE0_DESIGN.md](./PHASE0_DESIGN.md) for detailed system topology, container design trade-offs, versioning/rollback strategy, and secrets plan.  
> **Incident Report:** See [INCIDENT_REPORT.md](./INCIDENT_REPORT.md) for the documented deployment failure, investigation trail, fix, and design reflection.

### Live Deployment & Tested Rollback Proof
* **Live App (`http://129.121.94.117/`):** ![Live App](screenshots/05-live-app-browser.png)
* **Live Version Endpoint (`http://129.121.94.117/api/version`):** ![Live API Version](screenshots/06-live-api-version-browser.png)
* **Tested Rollback (`v1.0.2` → `05bfa3a` via `scripts/rollback.sh`):** ![Rollback Tested](screenshots/04-rollback-tested.png)

---

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Tech Stack & Image Pinning](#tech-stack--image-pinning)
3. [Project Structure](#project-structure)
4. [Prerequisites](#prerequisites)
5. [Quick Start](#quick-start)
6. [Verification & Testing](#verification--testing)
7. [Common Docker Operations](#common-docker-operations)
8. [Troubleshooting](#troubleshooting)
9. [License](#license)

---

## Architecture Overview

All services run inside isolated containers attached to a private Docker bridge network. Only the frontend Nginx container binds to host port `80`:

* **Single Entry Point (`http://localhost`):** `tynbook-frontend` serves the compiled React Single Page Application (`/`) and reverse-proxies all `/api`, `/sanctum`, and `/spa-auth` requests internally to `tynbook-backend`.
* **Isolated Application & Data Tiers:** Neither PHP-FPM (`port 9000`) nor MySQL (`port 3306`) is exposed to the host machine.
* **Persistent Storage:** MySQL data is stored in a Docker named volume (`mysql_data`), ensuring records survive container restarts and image rebuilds.
* **Health-Checked Startup:** `tynbook-backend` waits until `tynbook-db` passes its `mysqladmin ping` health check before caching configuration and running database migrations.

---

## Tech Stack & Image Pinning

Every service uses explicit version tags (zero `:latest` tags) to guarantee deterministic, reproducible builds across development and production environments:

| Tier | Container Name | Base Image(s) | Internal Port(s) | Host Port | Responsibility |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Frontend** | `tynbook-frontend` | `node:20-alpine` (build)<br>`nginx:1.27-alpine` (runtime) | `80` | `80` | Compiles React SPA and acts as reverse proxy for `/` and `/api` |
| **Backend** | `tynbook-backend` | `php:8.5-fpm-alpine`<br>`composer:2.8` | `80` (Nginx)<br>`9000` (PHP-FPM) | *Isolated* | Serves Laravel REST API, runs Artisan migrations, and connects to MySQL |
| **Database** | `tynbook-db` | `mysql:8.0` | `3306` | *Isolated* | Relational database with persistent named volume storage |

---

## Project Structure

```text
.
├── backend/
│   ├── docker/
│   │   ├── entrypoint.sh        # Runs config/route caching, migrations, PHP-FPM, and Nginx
│   │   └── nginx.conf           # Internal Nginx config forwarding PHP requests to 127.0.0.1:9000
│   ├── .dockerignore            # Excludes vendor/, .env, logs, and local caches from image build
│   ├── .env.example             # Template for backend environment variables
│   └── Dockerfile               # PHP 8.5-FPM + Nginx + Composer image definition
├── frontend/
│   ├── .dockerignore            # Excludes node_modules/, dist/, and local env files
│   ├── Dockerfile               # Multi-stage Node 20 build -> Nginx 1.27 runtime
│   └── nginx.conf               # Serves React SPA (try_files) and proxies /api to backend
├── .env.example                 # Template for root Docker Compose MySQL variables
├── .gitignore                   # Excludes .env, .DS_Store, and logs
├── docker-compose.yml           # Orchestrates frontend, backend, database, network, and volume
├── PHASE0_DESIGN.md             # Phase 0 architectural blueprint and design decisions
└── README.md                    # Setup, verification, and operational guide
```

---

## Prerequisites

* **Docker** (Engine 24+ / Docker Desktop)
* **Docker Compose** (`docker compose` v2+)

---

## Quick Start

### 1. Configure Environment Files

Copy the root environment template and set your database credentials:

```bash
cp .env.example .env
```

```env
DB_DATABASE=tynbook
DB_USERNAME=tynbook_user
DB_PASSWORD=your_db_password
DB_ROOT_PASSWORD=your_root_password
```

Copy `backend/.env.example` to `backend/.env` and ensure `DB_DATABASE`, `DB_USERNAME`, and `DB_PASSWORD` match your root `.env` (`docker-compose.yml` sets `DB_HOST=db` automatically):

```bash
cp backend/.env.example backend/.env
```

### 2. Build and Start the Stack

```bash
docker compose up -d --build
```

`tynbook-backend` will wait for `tynbook-db` to become healthy, cache Laravel's config/routes/views, and run `php artisan migrate --force`.

### 3. Grant Multi-Tenant Database Privileges (First-Time Setup)

Tynbook provisions a separate MySQL database per tenant. Grant `tynbook_user` permission to create and manage tenant databases:

```bash
docker compose exec db mysql -uroot -p<your_root_password> -e "GRANT ALL PRIVILEGES ON *.* TO 'tynbook_user'@'%' WITH GRANT OPTION; FLUSH PRIVILEGES;"
```

### 4. Seed the Database

```bash
docker compose exec backend php artisan db:seed --force
```

Default seeded accounts (`backend/database/seeders/DatabaseSeeder.php`):
* **Super Admin:** `admin@collectng.ng` / `password`
* **Demo User:** `demo@collectng.ng` / `password`

---

## Verification & Testing

1. **Check container health and status:**
   ```bash
   docker compose ps
   ```
   All three services (`db`, `backend`, `frontend`) should be `Up` (with `db` showing `healthy`).

2. **Open the application:**
   Visit **http://localhost** in your browser.

3. **Verify API proxying:**
   ```bash
   curl -i http://localhost/api/
   ```

---

## Common Docker Operations

```bash
# Follow live logs
docker compose logs -f backend
docker compose logs -f frontend

# Run Artisan commands inside the backend container
docker compose exec backend php artisan migrate --force
docker compose exec backend php artisan optimize:clear

# Stop containers (preserves mysql_data volume)
docker compose down

# Stop containers and wipe database volume
docker compose down -v
```

---

## Troubleshooting

* **`502 Bad Gateway` from frontend:** Verify `frontend/nginx.conf` proxies `/api/`, `/sanctum/`, and `/spa-auth/` to `http://backend:80` (not `:8000`).
* **`Access denied for user` in MySQL:** Ensure `DB_PASSWORD` in `backend/.env` matches `DB_PASSWORD` in the root `.env`. If the `mysql_data` volume was already initialized with a different password, run `docker compose down -v && docker compose up -d`.
* **`Access denied` when seeding or creating a tenant database:** Run the `GRANT ALL PRIVILEGES ON *.*` command in Step 3 of Quick Start.
* **`storage/logs/laravel.log` permission denied:** Ensure `chown -R www-data:www-data storage bootstrap/cache` runs after `php artisan` commands in `backend/docker/entrypoint.sh`.

---

## License

See [backend/LICENSE](./backend/LICENSE) and [frontend/LICENSE](./frontend/LICENSE) for licensing terms.
