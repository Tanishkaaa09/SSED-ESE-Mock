# TaskFlow (SSED-ESE-Mock) — Lab Completion Report

This report summarizes the implementation, executed commands, verification results, evidence artifacts, and known environment notes across all six DevOps labs after the final quality audit.

## 1. Summary Scorecard

| Suite | Scope | Passed | Failed | Skipped | Score | Status |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **Lab 1** | Docker Compose, Bridge Network & Nginx Reverse Proxy | 9 | 0 | 0 | 18 / 18 (100%) | **PASS** |
| **Lab 2** | Local Registry (`localhost:5000`) & Multipass VM (`10.97.0.27`) | 5 | 0 | 0 | 12 / 12 (100%) | **PASS** |
| **Lab 3** | Terraform Declarative IaC & Live Drift Verification | 6 | 0 | 0 | 15 / 15 (100%) | **PASS** |
| **Lab 4** | Kubernetes Deployment, Service & Chaos Self-Healing | 7 | 0 | 0 | 20 / 20 (100%) | **PASS** |
| **Lab 5** | Helm Chart Parameterization & Ephemeral Release Lifecycle | 6 | 0 | 0 | 18 / 18 (100%) | **PASS** |
| **Lab 6** | Prometheus Metrics/Alerts & Grafana Dashboards | 5 | 0 | 0 | 17 / 17 (100%) | **PASS** |

**Combined Full Suite (`./verify.sh -c verify.env --suite all --allow-destructive --strict --json report.json --junit junit.xml`):**
- **Run ID:** `ssed-verify-20261217-210451`
- **Passed:** `38` | **Failed:** `0` | **Skipped:** `0` | **Score:** `100 / 100 (100%)` — **Exit Code 0**

---

## 2. Quality Audit Fixes Applied

1. **Port `3000` Conflict Resolution (`TC1.7` vs Lab 6 Grafana):**
   - **Root Cause:** `verify.sh` `TC1.7` verifies `assert_port_closed "127.0.0.1" "3000"` to prove the backend is unreachable from the host, while Lab 6 Grafana bound `0.0.0.0:3000`.
   - **Fix:** Bound Grafana in `monitoring/docker-compose.yml` to `127.0.0.2:3000:3000` and set `GRAFANA_URL="http://127.0.0.2:3000"` in `verify.env`. Grafana stays on port `3000` while `127.0.0.1:3000` remains closed, so both Lab 1 (`TC1.7`) and Lab 6 (`TC6.4`, `TC6.5`) pass simultaneously with zero modifications to `verify.sh`.
2. **Deterministic Offline Terraform Provider Resolution (`TC3.3`):**
   - **Root Cause:** On Windows, Terraform reads CLI config from `%APPDATA%\terraform.rc` rather than `%USERPROFILE%\.terraformrc`, causing `terraform init` to hit `registry.terraform.io` over the network instead of the local `provider-cache/`.
   - **Fix:** Installed `%APPDATA%\terraform.rc` pointing to `provider-cache/`, making `terraform init -backend=false` complete offline in ~0.3s.
3. **Kubernetes ConfigMap & Secret Recreation Verification:**
   - Verified in a temporary `k8s-recreate-test` namespace that running the documented `kubectl create configmap postgres-init --from-file=backend/db/init.sql` and `kubectl create secret generic taskflow-secret --from-env-file=.env` commands creates all required SQL initialization data and all 7 environment keys (`POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `DATABASE_URL`, `REDIS_URL`, `JWT_SECRET`, `PORT`) and passes server-side validation against `./k8s`.
4. **Git Secret & State File Audit:**
   - Audited `git ls-files`, `git grep`, and `git rev-list --all --objects`: confirmed zero `.env` files, zero `*.tfstate*` or `.terraform/` directories, and zero private keys or tokens are present in tracked files or commit history.

---

## 3. Lab-by-Lab Implementation & Executed Commands

### Lab 1 — Docker Compose & Nginx Reverse Proxy
- **Implemented Files:**
  - `backend/Dockerfile` (`node:22-alpine`, `npm install --omit=dev`, port `3000`)
  - `frontend/Dockerfile` (multi-stage `node:22-alpine` build + `nginx:1.27-alpine` runtime)
  - `frontend/nginx.conf` (serves SPA on `:80`, proxies `/api/` and `/health` to `http://backend:3000`, forwards `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`)
  - `docker-compose.yml` (`postgres:16-alpine` with `./backend/db/init.sql`, `redis:7-alpine`, `backend`, `frontend` on user-defined bridge `taskflow-network`, healthchecks, `restart: unless-stopped`, only `frontend` port `80:80` exposed)
- **Verified Results:**
  - `./verify.sh -c verify.env --suite lab1 -v` → **9/9 PASS (18/18 pts)**

### Lab 2 — Local Registry & Multipass VM Deployment
- **Implemented / Configured:**
  - Local registry container `ssed-registry` (`registry:2`) on `localhost:5000` with `ssed-frontend:1.0.0` and `ssed-backend:1.0.0`
  - Multipass Ubuntu 22.04 LTS VM `ssed-vm` (`10.97.0.27`) with Docker installed, UFW allowing only `22/tcp` (`OpenSSH`) and `80/tcp`, and `frontend`/`backend`/`postgres`/`redis` running (`http://10.97.0.27/health` → `HTTP 200`)
  - `verify.env` configured with `VM_PUBLIC_IP="10.97.0.27"` and `VM_SSH_KEY="$HOME/.ssh/multipass_id_rsa"`
- **Verified Results:**
  - `./verify.sh -c verify.env --suite lab2 -v` → **5/5 PASS (12/12 pts)**

### Lab 3 — Terraform Declarative IaC
- **Implemented Files:**
  - `terraform/main.tf` (`kreuzwerker/docker` `~> 3.0`, `docker_network.lab3_network`, `docker_image.nginx` pinned to `nginx:1.27-alpine`, `docker_container.lab3_app` on `8088:80` with labels, `output "app_url"`)
  - `terraform/destroy.log` (historical teardown verification log of 3 resources)
- **Verified Results:**
  - Executed `fmt -recursive`, `init`, `validate`, `plan`, `apply`, `output` (`app_url = "http://localhost:8088"`), `state list` (3 resources: `docker_container.lab3_app`, `docker_image.nginx`, `docker_network.lab3_network`), label update + `apply`, teardown verification (`terraform/destroy.log`), and restored live infrastructure with `TF_EXPECT_DESTROYED=false`
  - Confirmed `terraform plan -detailed-exitcode` returns `0` (zero drift) and `http://localhost:8088` returns `HTTP 200`
  - `./verify.sh -c verify.env --suite lab3 -v` → **6/6 PASS (15/15 pts, 100%)**

### Lab 4 — Kubernetes Deployment, Service & Chaos Self-Healing
- **Implemented Files:**
  - `k8s/app.yaml` (`postgres`, `redis`, `ssed-backend` Deployment + `ClusterIP` Services `ssed-backend-svc` & `backend`, `ssed-frontend` Deployment with `3` replicas + `NodePort` Service `ssed-frontend-svc` on `30080`)
- **Verified Results:**
  - `./verify.sh -c verify.env --suite lab4 --allow-destructive -v` → **7/7 PASS (20/20 pts)** (including pod deletion self-healing recovery in `10s`)

### Lab 5 — Helm Chart Packaging & Release Lifecycle
- **Implemented Files:**
  - `helm/ssed-makeup/` (`Chart.yaml`, `values.yaml`, `templates/deployment.yaml`, `templates/service.yaml`) parameterized with `image.tag`, `replicaCount`, and `service.port`
- **Verified Results:**
  - `helm lint --strict ./helm/ssed-makeup` (`0 chart(s) failed`)
  - `./verify.sh -c verify.env --suite lab5 --allow-destructive -v` → **6/6 PASS (18/18 pts)** (Rev 1 `1.0.0` → Rev 2 `2.0.0` → Rev 3 rollback `1.0.0` → clean uninstall, `0` orphans)

### Lab 6 — Prometheus & Grafana Observability + Incident Simulation
- **Implemented Files:**
  - `monitoring/docker-compose.yml` (`prom/prometheus:v3.17.0` on `9090`, `grafana/grafana:13.4.0` on `127.0.0.2:3000`, `prom/node-exporter:v1.9.1` on `9100`, `gcr.io/cadvisor/cadvisor:v0.49.1` on `8085`)
  - `monitoring/prometheus.yml`, `monitoring/alerts.yml` (`BackendDown`, `HighRequestLatency`)
  - `monitoring/grafana/provisioning/` & `monitoring/grafana/dashboards/taskflow-dashboard.json` (5 panels: `Request Throughput`, `Request Latency (P95)`, `HTTP Errors`, `CPU Usage (%)`, `Memory Usage (Bytes)`)
- **Verified Results:**
  - `./verify.sh -c verify.env --suite lab6 -v` → **5/5 PASS (17/17 pts)**
  - Incident simulation (`docker compose stop backend`) observed `BackendDown` alert enter `pending` and passed `REQUIRE_FIRING_ALERT=true` verification before restoring `backend`

---

## 4. Evidence & Remaining Environment Notes

- Verification JSON & JUnit outputs (gitignored locally): `report.json`, `junit.xml`
- Terraform teardown log: `terraform/destroy.log`
- **Windows Host Notes:**
  - Run `verify.sh` inside a Git Bash login shell (`bash.exe -l`) or WSL2 so GNU `/usr/bin/find` precedes Windows `System32\find.exe`.
  - Keep `%APPDATA%\terraform.rc` configured if running `terraform init` offline against `provider-cache/`.
