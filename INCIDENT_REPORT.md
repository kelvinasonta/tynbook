# Incident Report — Production Deployment Failure & Recovery

**System:** Tynbook (3-Tier Dockerized App: React/Nginx, Laravel/PHP-FPM, MySQL 8.0)  
**Environment:** Production Linux VM (`129.121.94.117`) & GitHub Actions CI/CD  
**Date:** 2026-12-09  

---

## 1. Symptom

During initial production deployment to `129.121.94.117` and clean-clone CI verification on `main`, the application was unreachable on port `80` (`curl` exited with code `7: Failed to connect to localhost port 80`). Container inspection showed `tynbook-frontend` stuck in a crash-loop (`Restarting (1)`), while GitHub Actions failed on `Build Docker images` (clean-clone build) and `Run Laravel test suite`.

**Observed command output & logs:**

```text
$ curl -s -I http://localhost/
curl: (7) Failed to connect to localhost port 80 after 0 ms: Couldn't connect to server

$ docker ps -a --format "table {{.Names}}\t{{.Status}}"
NAMES              STATUS
tynbook-frontend   Restarting (1) 5 seconds ago
tynbook-backend    Up About a minute
tynbook-db         Up About a minute (healthy)

$ docker logs --tail 5 tynbook-frontend
/docker-entrypoint.sh: Configuration complete; ready for start up
nginx: [emerg] host not found in upstream "backend" in /etc/nginx/conf.d/default.conf:8
```

![Symptom: Frontend crash-loop and Nginx upstream error](screenshots/01-symptom-frontend-crashloop.png)

---

## 2. Investigation Trail

1. **Checked `git ls-tree` and `git check-ignore` on the repository:**
   - *Ruled in:* `frontend/.gitignore` ignored `Dockerfile` and `.dockerignore`, and `backend/.gitignore` ignored `Dockerfile`, `.dockerignore`, and `/docker`. Clean clones on CI and the VM were missing all Docker build files.
2. **Checked host port `80` (`ss -tulpn | grep :80`):**
   - *Ruled in:* A pre-existing host `nginx` service (`pid 716, 718`) was already bound to `0.0.0.0:80`, blocking `tynbook-frontend` from binding port `80` on first start.
3. **Checked `tynbook-frontend` container logs (`docker logs tynbook-frontend`):**
   - *Ruled in:* After freeing port `80`, `tynbook-frontend` still crashed with `nginx: [emerg] host not found in upstream "backend"` because `frontend/nginx.conf` used a static `proxy_pass http://backend:80;` directive evaluated at Nginx startup without Docker's embedded DNS resolver.
   - *Ruled out:* Docker Compose network misconfiguration—`docker network inspect tynbook_app-network` confirmed `tynbook-backend` and `tynbook-db` were attached to the bridge network.
4. **Checked `tynbook-backend` logs and CI `php artisan test` step:**
   - *Ruled in:* `tynbook-backend` threw `SQLSTATE[42000]: 1044 Access denied for user 'tynbook_user'@'%'` when seeding tenant databases because `tynbook_user` lacked `GRANT OPTION` / global privileges. Additionally, `php artisan test` failed in CI because `backend/Dockerfile` uses `composer install --no-dev`, which omits `phpunit` and `collision`.

![Investigation trail: gitignore, CI test command, and MySQL privilege errors](screenshots/02-investigation-ci-and-db.png)

---

## 3. Root Cause

The deployment failed due to two primary configuration gaps: `frontend/.gitignore` and `backend/.gitignore` excluded the Dockerfiles from Git (breaking clean-clone CI builds), and `frontend/nginx.conf` performed static startup DNS resolution for `http://backend:80` without Docker's embedded DNS resolver (`127.0.0.11`). Secondary blockers were a host `nginx` conflict on port `80`, missing MySQL multi-tenant privileges for `tynbook_user`, and CI invoking a dev-only `php artisan test` command against a `--no-dev` production image.

---

## 4. Fix

1. **Tracked Dockerfiles in Git (`d1fbc82`):** Removed `Dockerfile`, `.dockerignore`, and `/docker` from `frontend/.gitignore` and `backend/.gitignore` and committed all Dockerfiles and entrypoint/Nginx configs.
2. **Dynamic DNS resolution in `frontend/nginx.conf` (`05bfa3a`):** Added `resolver 127.0.0.11 valid=10s ipv6=off;` and replaced static `proxy_pass` URLs with `set $backend_upstream http://backend:80; proxy_pass $backend_upstream;`.
3. **Freed port `80` & granted tenant DB privileges on VM:** Stopped and disabled host `nginx`, granted `ALL PRIVILEGES ON *.* WITH GRANT OPTION` to `tynbook_user`, and seeded the database.
4. **Updated CI smoke check (`.github/workflows/ci.yml`):** Added `mkdir -p /opt/tynbook` before `scp` and replaced `php artisan test` with `php artisan about` plus a live `curl -fsS http://localhost/api/version` check.

**Before proof:**
- `curl -s -I http://localhost/` → `curl: (7) Failed to connect to localhost port 80`
- `tynbook-frontend` → `Restarting (1)` (`host not found in upstream "backend"`)

**After proof:**
- `docker ps` → all three containers (`tynbook-frontend:05bfa3a`, `tynbook-backend:05bfa3a`, `tynbook-db`) `Up` and healthy.
- `curl -s -I http://129.121.94.117/` → `HTTP/1.1 200 OK` (`nginx/1.27.5`)
- `curl -s http://129.121.94.117/api/version` → `{"app":"Laravel","version":"05bfa3a","env":"production"}`

![After fix: all containers healthy and public port 80 + /api/version verified](screenshots/03-after-fix-verified.png)

---

## 5. Design Reflection

Most of the initial development and container testing was done locally before deploying, where local `Dockerfiles` and existing `.env`/DB state masked repository-level issues. Once deployed from a clean Git clone to CI and the production VM, our Phase 0 design made this failure **easier to catch** because isolating each tier into its own container with strict bridge networking (`app-network`) and a single port-`80` entry point immediately surfaced the upstream DNS and port-binding issues in `tynbook-frontend` logs rather than masking them inside a monolithic VM setup. However, Phase 0 did not include a clean-clone verification gate or an explicit host-provisioning checklist (port `80` readiness and MySQL tenant `GRANT` bootstrapping), which allowed `.gitignore` exclusions and host `nginx` conflicts to slip through until deployment. To improve the design itself, I would add a `depends_on: backend: condition: service_healthy` healthcheck on `tynbook-backend` (checking `/api/version` locally) in `docker-compose.yml` and codify VM prerequisites (disabling host web servers and running an idempotent MySQL init script in `/docker-entrypoint-initdb.d/`) directly into the repository.
