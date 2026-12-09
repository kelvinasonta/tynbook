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
```

### Why Each Tier Is Its Own Container
* **Frontend (`tynbook-frontend`):** Compiles the React SPA in a multi-stage `node:20-alpine` build and serves only static assets via `nginx:1.27-alpine`. Separating it from PHP/Laravel keeps the public edge lightweight, removes Node.js from production, and lets frontend assets scale or rebuild independently.
* **Backend (`tynbook-backend`):** Runs PHP 8.5-FPM + internal Nginx for Laravel API business logic and migrations. Isolating it from the frontend prevents direct public exposure of PHP-FPM (`9000`) and isolates application dependencies.
* **Database (`tynbook-db`):** Runs `mysql:8.0` with a named volume (`mysql_data`). Keeping the database in its own container ensures data persists across backend/frontend redeployments and prevents direct internet access (port `3306` is never published to the host).

### Container Specifications & Image Pinning
Every base image uses an explicit version tag (zero `:latest` tags) to guarantee reproducible builds across local and production environments.

| Service | Container Name | Base Image(s) | Internal Port | Host Port | Role |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Frontend** | `tynbook-frontend` | `node:20-alpine` (build)<br>`nginx:1.27-alpine` (runtime) | `80` | `80` | Entry point; serves React SPA (`/`) and proxies `/api` to Backend |
| **Backend** | `tynbook-backend` | `php:8.5-fpm-alpine`<br>`composer:2.8` | `80` (Nginx)<br>`9000` (PHP-FPM) | *None* | Executes Laravel API business logic, queues/caching, and DB migrations |
| **Database** | `tynbook-db` | `mysql:8.0` | `3306` | *None* | Stores relational application data with health-checked startup |

---

## 2. Network Topology & Request Flow
All three containers attach to a single user-defined bridge network (`app-network`). Only the Frontend container publishes port `80` to the host machine; Backend and Database containers are completely isolated from external access.

1. **Client → Frontend (`http://<VM_IP>/`):**
   * Host port `80` forwards incoming HTTP traffic to `tynbook-frontend:80`.
   * Static files and client-side React routes resolve via `try_files $uri $uri/ /index.html;`.
2. **Frontend → Backend (`http://<VM_IP>/api/*`):**
   * Requests matching `/api`, `/sanctum`, or `/spa-auth` are reverse-proxied internally over Docker DNS to `http://backend:80` with `Host` and `X-Forwarded-*` headers preserved.
   * Internal Nginx inside the Backend container passes PHP requests to `php-fpm` on `127.0.0.1:9000`.
3. **Backend → Database (`db:3306`):**
   * Laravel connects to `mysql:8.0` over the internal network using the service hostname `db` on port `3306`.

---

## 3. Versioning and Tagging Strategy (Section 2.2)

### Image Tagging Rules (No Bare `:latest` Pushes)
Every CI/CD build on `main` builds and pushes both `kelvo4799/tynbook-backend` and `kelvo4799/tynbook-frontend` with **two immutable tags**:
1. **Commit SHA tag:** `<7-char-git-sha>` (e.g., `a1b2c3d`) — ties the running container directly to an exact Git commit.
2. **Sequential release tag:** `v1.0.<github_run_number>` (e.g., `v1.0.42`) — human-readable release identifier.

Bare `:latest` tags are never pushed by CI and never referenced in `docker-compose.yml` (`${IMAGE_TAG:?IMAGE_TAG is required}` enforces an explicit tag).

### Verifying the Live Production Version at Any Moment
Anyone on the team can verify the exact version running in production in two ways:
1. **HTTP API check (no SSH needed):**
   ```bash
   curl -s http://129.121.94.117/api/version
   ```
   Returns JSON containing `version` (injected from `IMAGE_TAG` via `APP_VERSION`).
2. **VM container & env check (via SSH):**
   ```bash
   grep '^IMAGE_TAG=' /opt/tynbook/.env
   docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
   ```

### Step-by-Step Rollback Procedure
If a deployment introduces a regression, roll back to the previous known-good tag (e.g., `<prev_sha>` or `v1.0.<prev_run>`):
1. **Identify the last known-good tag** from GitHub Actions run history or Docker Hub (`kelvo4799/tynbook-backend` / `tynbook-frontend`).
2. **SSH into the production VM:**
   ```bash
   ssh root@129.121.94.117
   cd /opt/tynbook
   ```
3. **Update `IMAGE_TAG` in `/opt/tynbook/.env` to the known-good tag:**
   ```bash
   sed -i 's/^IMAGE_TAG=.*/IMAGE_TAG=<last_known_good_tag>/' .env
   ```
4. **Pull and recreate the containers with the previous image:**
   ```bash
   docker compose pull
   docker compose up -d
   ```
5. **Verify the rollback succeeded:**
   ```bash
   docker ps --format "table {{.Names}}\t{{.Image}}\t{{.Status}}"
   curl -s http://localhost/api/version
   ```

---

## 4. Secrets Handling Plan (Section 2.3)

**Policy:** Zero secrets are hardcoded in any `Dockerfile`, `docker-compose.yml`, or source file, and no `.env` file is ever committed to Git (`.env` and `backend/.env` are excluded via `.gitignore` and `.dockerignore`).

| Secret | Purpose | Where It Lives (CI/CD) | Where It Lives (Production VM) |
| :--- | :--- | :--- | :--- |
| `DB_PASSWORD` | MySQL app user password | GitHub Actions CI job (ephemeral test value) | `/opt/tynbook/.env` & `/opt/tynbook/backend/.env` |
| `DB_ROOT_PASSWORD` | MySQL root password | GitHub Actions CI job (ephemeral test value) | `/opt/tynbook/.env` |
| `APP_KEY` | Laravel encryption key | Generated ephemerally during CI test job | `/opt/tynbook/backend/.env` |
| `DOCKERHUB_USERNAME` | Docker Hub registry username | GitHub Repository Secrets | N/A (public images pulled) |
| `DOCKERHUB_TOKEN` | Docker Hub access token for pushing images | GitHub Repository Secrets | N/A |
| `VM_HOST` | Production VM IP address | GitHub Repository Secrets | N/A |
| `VM_USER` | SSH username on production VM | GitHub Repository Secrets | N/A |
| `VM_SSH_KEY` | Private SSH key for CI → VM deployment | GitHub Repository Secrets | Public key in `/root/.ssh/authorized_keys` |

---

## 5. Key Architectural Decisions & Trade-Offs
* **Multi-Stage Frontend Build:** Compiling React in `node:20-alpine` and copying only the static `dist/` bundle into `nginx:1.27-alpine` keeps the final runtime image lightweight and removes Node.js from production.
* **Single-Domain Reverse Proxy:** Routing both `/` and `/api` through the Frontend Nginx container eliminates Cross-Origin Resource Sharing (CORS) complexity and keeps only port `80` exposed publicly.
* **Combined Nginx + PHP-FPM in Backend:** Running Nginx and PHP-FPM inside the Backend container allows standard HTTP proxying (`http://backend:80`) from Frontend Nginx without exposing FastCGI directly across containers.
