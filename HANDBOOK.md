# Laravel Docker Production Handbook

A complete reference for dockerizing any Laravel app with hardened security, host nginx reverse proxy, fail2ban, and GitLab CI/CD.

---

## Directory Structure

```
laravel-docker/
├── compose.prod.yaml                    # Docker Compose (templatized)
├── env.docker.example                   # Docker-specific .env vars
├── HANDBOOK.md                          # This file
│
├── docker/
│   ├── common/php-fpm/
│   │   ├── Dockerfile                   # PHP-FPM multi-stage (base → vendor → production → cli)
│   │   └── conf.d/
│   │       └── 20-status-path.conf      # FPM status endpoint for healthcheck
│   └── production/
│       ├── nginx/
│       │   ├── Dockerfile               # Non-root nginx with Vite asset build
│       │   ├── nginx.conf               # Hardened server block
│       │   ├── security.conf            # HTTP-level rate limits, bot maps, log format
│       │   └── entrypoint.sh
│       ├── php-fpm/
│       │   └── entrypoint.sh            # tmpfs ownership fix + packages.php restore
│       └── supervisor/
│           ├── Dockerfile               # Supervisor on top of php-fpm image
│           └── conf.d/
│               └── laravel-worker.conf  # Queue workers + scheduler
│
├── host/
│   ├── nginx/
│   │   ├── app-proxy.conf              # Reverse proxy template (per-app)
│   │   └── nginx-http-block.conf       # Rate limit zones for /etc/nginx/nginx.conf
│   └── fail2ban/
│       ├── filter.d/
│       │   ├── nginx-limit-req.conf     # Matches 429 responses
│       │   ├── nginx-forbidden.conf     # Matches 403 responses
│       │   ├── nginx-botsearch.conf     # Matches scanner paths (wp-admin, .env, etc.)
│       │   ├── nginx-silent-drop.conf   # Matches 502 (from Docker nginx 444 drops)
│       │   └── nginx-auth-bruteforce.conf # Matches failed login attempts
│       └── jail.d/
│           └── nginx-APPNAME.conf       # Per-app jail template
│
└── cicd/
    └── docker-php.yaml                  # GitLab CI/CD pipeline template
```

---

## Step 1: Prepare the Laravel App

### 1.1 Copy the docker/ folder into your Laravel project root

```bash
cp -r docker/ /path/to/your-laravel-app/docker/
cp compose.prod.yaml /path/to/your-laravel-app/
```

### 1.2 Customize

Search and replace in `compose.prod.yaml`:
- `${APP_NAME:-laravel}` — set `APP_NAME` in your `.env` or replace the default
- Network name `app-network` — rename if running multiple apps
- Volume names `app-storage`, `app-redis` — rename per app to avoid collisions

In `docker/production/supervisor/Dockerfile`:
- Replace `${APP_NAME}-php-fpm-base` with your actual app name

### 1.3 Set up .env

Merge `env.docker.example` into your Laravel `.env`:

```bash
# Generate a strong Redis password
openssl rand -base64 32

# Add to .env
APP_NGINX_PORT=8081          # unique per app on the host
REDIS_PASSWORD=<generated>
REDIS_HOST=redis
DB_HOST=host.docker.internal
CACHE_DRIVER=redis
SESSION_DRIVER=redis
QUEUE_CONNECTION=redis
```

---

## Step 2: Build and Deploy

```bash
cd /path/to/your-laravel-app

# Build all images
docker compose -f compose.prod.yaml build

# Start services
docker compose -f compose.prod.yaml up -d

# Wait for health check, then run migrations
docker compose -f compose.prod.yaml run --rm php-cli php artisan migrate --force

# Verify
docker compose -f compose.prod.yaml ps
docker compose -f compose.prod.yaml exec php-fpm php-fpm-healthcheck
```

---

## Step 3: Host Nginx Reverse Proxy

### 3.1 Add rate limit zones (once per server)

Add the contents of `host/nginx/nginx-http-block.conf` inside the `http {}` block of `/etc/nginx/nginx.conf`:

```bash
sudo vi /etc/nginx/nginx.conf
```

Add inside `http { ... }`:
```nginx
limit_req_zone $binary_remote_addr zone=proxy_general:10m rate=10r/s;
limit_req_zone $binary_remote_addr zone=proxy_auth:10m rate=5r/s;
limit_conn_zone $binary_remote_addr zone=proxy_conn:10m;

ssl_protocols TLSv1.2 TLSv1.3;
```

### 3.2 Create the site config (per app)

```bash
# Copy template
sudo cp host/nginx/app-proxy.conf /etc/nginx/sites-available/myapp

# Replace placeholders
sudo sed -i 's/APPNAME/myapp/g; s/APPDOMAIN/myapp.example.com/g; s/APP_PORT/8081/g' \
    /etc/nginx/sites-available/myapp

# Enable
sudo ln -s /etc/nginx/sites-available/myapp /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
```

### 3.3 SSL with Certbot

```bash
sudo certbot --nginx -d myapp.example.com
```

---

## Step 4: Fail2ban

### 4.1 Install filters (once per server)

```bash
sudo cp host/fail2ban/filter.d/*.conf /etc/fail2ban/filter.d/
```

### 4.2 Create jails (per app)

```bash
# Copy and customize the jail template
sudo cp host/fail2ban/jail.d/nginx-APPNAME.conf /etc/fail2ban/jail.d/nginx-myapp.conf
sudo sed -i 's/APPNAME/myapp/g' /etc/fail2ban/jail.d/nginx-myapp.conf

# Restart
sudo systemctl restart fail2ban

# Verify all jails loaded
sudo fail2ban-client status
```

### 4.3 Verify

```bash
# Check a specific jail
sudo fail2ban-client status myapp-auth-bruteforce

# Test filter against logs
sudo fail2ban-regex /var/log/nginx/myapp-access.log /etc/fail2ban/filter.d/nginx-forbidden.conf

# Test ban/unban
sudo fail2ban-client set myapp-forbidden banip 192.0.2.1
sudo fail2ban-client set myapp-forbidden unbanip 192.0.2.1
```

### 4.4 Adding another app

Filters are shared. Only create a new jail file:

```bash
sudo cp /etc/fail2ban/jail.d/nginx-myapp.conf /etc/fail2ban/jail.d/nginx-newapp.conf
sudo sed -i 's/myapp/newapp/g' /etc/fail2ban/jail.d/nginx-newapp.conf
sudo systemctl restart fail2ban
```

---

## Step 5: GitLab CI/CD

### 5.1 Add the template to your cicd-templates repo

Copy `cicd/docker-php.yaml` to your `beetleware/cicd-templates` repo at `pipelines/docker-php.yaml`.

### 5.2 Use in your project's .gitlab-ci.yml

```yaml
include:
  - project: 'beetleware/cicd-templates'
    file: 'pipelines/docker-php.yaml'
    ref: 'main'

myapp-deploy:
  extends: .docker_php_deploy_template
  variables:
    DEPLOY_PATH: "/var/www/myapp"
    RUN_MIGRATE: "true"
    # See template for all available variables:
    # COMPOSE_FILE, DOCKER_BUILD_NO_CACHE, DOCKER_BUILD_PARALLEL,
    # HEALTHCHECK_SERVICE, HEALTHCHECK_CMD, HEALTHCHECK_WAIT,
    # HEALTHCHECK_RETRIES, CLI_SERVICE, PHP_BIN, ARTISAN,
    # RUN_MIGRATE, RUN_SEED, RUN_MIGRATE_SEED, RUN_OPTIMIZE_CLEAR,
    # EXTRA_ARTISAN_COMMANDS, DOCKER_PRUNE_IMAGES, DOCKER_PRUNE_BUILD_CACHE
  tags:
    - my-runner
  rules:
    - if: '$CI_COMMIT_BRANCH == "demo"'
      when: on_success
```

---

## Security Checklist

### Container Level
- [x] `read_only: true` on all persistent services
- [x] `security_opt: no-new-privileges:true` on all services
- [x] `cap_drop: ALL` everywhere, only necessary caps added back
- [x] Resource limits (CPU, memory, PIDs) on every service
- [x] Non-root nginx (uid 1001)
- [x] PHP code owned `root:www-data` (read-only to workers)
- [x] Redis authenticated with `--requirepass`
- [x] Redis runs as non-root `user: "999:999"`
- [x] Redis dangerous commands renamed (`FLUSHALL`, `FLUSHDB`, `DEBUG`)
- [x] Redis image pinned to specific version
- [x] Scoped tmpfs (no writable host mounts)
- [x] Health checks on php-fpm and redis
- [x] PHP-CLI in `cli` profile (doesn't start by default)
- [x] Isolated bridge network

### Docker Nginx
- [x] 3-tier rate limiting (general, auth, php)
- [x] 30+ bad bots/scanners blocked by user agent
- [x] Bad referer blocking
- [x] HTTP method whitelist (444 silent drop for others)
- [x] Attack path honeypots (wp-admin, phpmyadmin, .aws, .kube)
- [x] Sensitive file blocking (.env, .git, composer.*, .sql, .bak)
- [x] PHP execution blocked in /storage/
- [x] Security headers (CSP, Permissions-Policy, X-Frame-Options, etc.)
- [x] Buffer overflow protection + timeouts
- [x] FastCGI hardening (hidden X-Powered-By, try_files =404)
- [x] Fail2ban-compatible log format

### Host Nginx Proxy
- [x] HSTS with preload at SSL termination
- [x] TLSv1/1.1 disabled
- [x] Dual-layer rate limiting
- [x] Dedicated per-app log files
- [x] `proxy_hide_header X-Powered-By` and `Server`
- [x] Buffer hardening

### Fail2ban
- [x] 5 jails per app (rate limit, forbidden, botsearch, silent drop, auth brute force)
- [x] Per-app isolated log files
- [x] Escalating ban times (1h → 2h → 4h → 24h)
- [x] Shared filters, per-app jails

---

## Jail Reference

| Jail | Trigger | Threshold | Ban Time |
|------|---------|-----------|----------|
| `APPNAME-limit-req` | 429 (rate limited) | 10 in 5min | 1 hour |
| `APPNAME-forbidden` | 403 (blocked) | 5 in 5min | 2 hours |
| `APPNAME-botsearch` | Scanner paths (404/403/502) | 10 in 5min | 1 hour |
| `APPNAME-silent-drop` | 502 (Docker 444 drops) | 3 in 2min | 24 hours |
| `APPNAME-auth-bruteforce` | Failed login (401/403/422/429) | 8 in 10min | 4 hours |

---

## Common Operations

```bash
# Rebuild and redeploy
docker compose -f compose.prod.yaml build
docker compose -f compose.prod.yaml up -d

# Run artisan commands
docker compose -f compose.prod.yaml run --rm php-cli php artisan migrate --force
docker compose -f compose.prod.yaml run --rm php-cli php artisan optimize:clear
docker compose -f compose.prod.yaml run --rm php-cli php artisan queue:restart

# Check supervisor workers
docker compose -f compose.prod.yaml exec supervisor supervisorctl status

# View logs
docker compose -f compose.prod.yaml logs -f nginx
docker compose -f compose.prod.yaml logs -f php-fpm

# Check fail2ban
sudo fail2ban-client status
sudo fail2ban-client status myapp-auth-bruteforce

# Unban an IP
sudo fail2ban-client set myapp-forbidden unbanip 1.2.3.4
```
