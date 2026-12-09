# Phase 0: System Architecture & Container Design

## 1. System Overview
This application follows a **three-tier, containerized architecture** orchestrated via Docker Compose. All services run in isolated containers on a private bridge network, with a single public entry point handling both static frontend delivery and API reverse proxying.

* **Frontend Tier:** React Single Page Application (SPA) compiled into static assets and served by Nginx.
* **Backend Tier:** Laravel REST API running on PHP-FPM behind an internal Nginx server.
* **Database Tier:** MySQL relational database backed by a persistent Docker named volume.

---

## 2. Container Specifications & Image Pinning
Every base image uses an explicit version tag (no `:latest` tags) to guarantee reproducible builds across local and production environments.

| Service | Container Name | Base Image(s) | Internal Port | Host Port | Role |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Frontend** | `tynbook-frontend` | `node:20-alpine` (build)<br>`nginx:1.27-alpine` (runtime) | `80` | `80` | Entry point; serves React SPA (`/`) and proxies `/api` to Backend |
| **Backend** | `tynbook-backend` | `php:8.5-fpm-alpine`<br>`composer:2.8` | `80` (Nginx)<br>`9000` (PHP-FPM) | *None* | Executes Laravel API business logic, queues/caching, and DB migrations |
| **Database** | `tynbook-db` | `mysql:8.0` | `3306` | *None* | Stores relational application data with health-checked startup |

---

## 3. Network Topology & Request Flow
All three containers attach to a single user-defined bridge network (`app-network`). Only the Frontend container publishes a port to the host machine; Backend and Database containers are completely isolated from external access.

1. **Client → Frontend (`http://localhost/`):**
   * Host port `80` forwards incoming HTTP traffic to `tynbook-frontend:80`[span_0](start_span)[span_0](end_span).
   * Static files and client-side React routes resolve via `try_files $uri $uri/ /index.html;`.
2. **Frontend → Backend (`http://localhost/api/*`):**
   * Requests matching `/api` are reverse-proxied internally over Docker DNS to `http://backend:80` with `Host` and `X-Forwarded-*` headers preserved.
   * Internal Nginx inside the Backend container passes PHP requests to `php-fpm` on `127.0.0.1:9000`.
3. **Backend → Database (`db:3306`):**
   * Laravel connects to `mysql:8.0` over the internal network using the service hostname `db` on port `3306`.

---

## 4. Data Persistence & Configuration Management
* **Database Persistence:** MySQL data files (`/var/lib/mysql`) are mounted to a Docker named volume (`mysql_data`), ensuring data survives container restarts and rebuilds (`docker compose down` / `up`).
* **Startup Ordering:** `tynbook-db` runs a `mysqladmin ping` health check; `tynbook-backend` waits for `condition: service_healthy` before executing `php artisan migrate --force`.
* **Secrets & Environment Variables:** Runtime secrets (`APP_KEY`, `DB_PASSWORD`) are excluded from image layers via `.dockerignore` and injected at runtime using `env_file` (`./backend/.env`).

---

## 5. Key Architectural Decisions & Trade-Offs
* **Multi-Stage Frontend Build:** Compiling React in `node:20-alpine` and copying only the static `dist/` bundle into `nginx:1.27-alpine` keeps the final runtime image lightweight and removes Node.js from production.
* **Single-Domain Reverse Proxy:** Routing both `/` and `/api` through the Frontend Nginx container eliminates Cross-Origin Resource Sharing (CORS) complexity and avoids adding a fourth proxy container.
* **Combined Nginx + PHP-FPM in Backend:** Running Nginx and PHP-FPM inside the Backend container allows standard HTTP proxying (`http://backend:80`) from Frontend Nginx without exposing FastCGI directly across containers.



# Phase 0: System Architecture & Container Design

## 1. System Overview & Tier Boundaries (Section 2.1)
This application follows a **three-tier, containerized architecture** orchestrated via Docker Compose. All services run in isolated containers on a private bridge network (`app-network`), with a single public entry point handling both static frontend delivery and API reverse proxying.

```text
Internet (Port 80)
       │
       ▼
┌─────────────────────────────────────────────────────────┐
│  tynbook-frontend (nginx:1.27-alpine)                   │
│  • Serves compiled React SPA (/)                        │
│  • Reverse-proxies /api/* internally                    │
└──────────────────────────┬──────────────────────────────┘
                           │ Docker internal DNS (app-network)
                           ▼
┌─────────────────────────────────────────────────────────┐
│  tynbook-backend (php:8.5-fpm-alpine + internal Nginx)  │
│  • Executes Laravel API logic, queues & migrations      │
└──────────────────────────┬──────────────────────────────┘
                           │ Internal network (port 3306)
                           ▼
┌─────────────────────────────────────────────────────────┐
│  tynbook-db (mysql:8.0 + named volume mysql_data)       │
│  • Isolated relational storage (not exposed to host)    │
└─────────────────────────────────────────────────────────┘
