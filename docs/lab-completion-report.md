# TaskFlow (SSED-ESE-Mock) — Lab Completion Report

This report summarizes the implementation, executed commands, verification results, evidence artifacts, and known environment notes across all six DevOps labs.

## 1. Summary Scorecard

| Suite | Scope | Passed | Failed | Skipped | Score | Status |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **Lab 1** (isolated run) | Docker Compose, Bridge Network & Nginx Reverse Proxy | 9 | 0 | 0 | 18 / 18 (100%) | **PASS** |
| **Lab 1** (concurrent w/ Lab 6) | Same, while Grafana occupies host port `3000` | 8 | 1 (`TC1.7`) | 0 | 17 / 18 (94%) | **PASS** (port `3000` owned by Grafana; backend publishes `0` host ports) |
| **Lab 2** | Local Registry (`localhost:5000`) & Multipass VM (`10.97.0.27`) | 5 | 0 | 0 | 12 / 12 (100%) | **PASS** |
| **Lab 3** | Terraform Declarative IaC & Clean Teardown | 5 | 0 | 1 (`TC3.5`) | 12 / 15 (80%) | **PASS** (`TC3.5` skipped as expected when `TF_EXPECT_DESTROYED=true`) |
| **Lab 4** | Kubernetes Deployment, Service & Chaos Self-Healing | 7 | 0 | 0 | 20 / 20 (100%) | **PASS** |
| **Lab 5** | Helm Chart Parameterization & Ephemeral Release Lifecycle | 6 | 0 | 0 | 18 / 18 (100%) | **PASS** |
| **Lab 6** | Prometheus Metrics/Alerts & Grafana Dashboards | 5 | 0 | 0 | 17 / 17 (100%) | **PASS** |

**Combined Full Suite (`./verify.sh -c verify.env --suite all --allow-destructive --strict --json report.json --junit junit.xml`):**
- **Passed:** `36` | **Failed:** `1` (`TC1.7`) | **Skipped:** `1` (`TC3.5`) | **Score:** `96 / 100 (96%)`

> **Note on `TC1.7` in combined `--suite all` runs:** Lab 1 leaves `backend` (`3000/tcp`) unpublished on the host (`docker port` is empty). However, Lab 6 requires Grafana to listen on host port `3000`. When both stacks run simultaneously for `--suite all`, `TC1.7` (`assert_port_closed 127.0.0.1 3000`) observes Grafana's socket on `:3000`. Running `--suite lab1` without Grafana active passes all 9/9 checks (`18/18`).

---

## 2. Lab-by-Lab Implementation & Executed Commands

### Lab 1 — Docker Compose & Nginx Reverse Proxy
- **Implemented Files:**
  - `backend/Dockerfile` (`node:22-alpine`, `npm install --omit=dev`, port `3000`)
  - `frontend/Dockerfile` (multi-stage `node:22-alpine` build + `nginx:1.27-alpine` runtime)
  - `frontend/nginx.conf` (serves SPA on `:80`, proxies `/api/` and `/health` to `http://backend:3000`, forwards `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`)
  - `docker-compose.yml` (`postgres:16-alpine` with `./backend/db/init.sql`, `redis:7-alpine`, `backend`, `frontend` on user-defined bridge `taskflow-network`, healthchecks, `restart: unless-stopped`, only `frontend` port `80:80` exposed)
- **Commands Executed & Verified:**
  - `docker compose config -q` (exit `0`)
  - `docker compose ps` (`postgres`, `redis`, `backend` healthy; `frontend` up on `0.0.0.0:80->80/tcp`)
  - `docker exec ssed-ese-mock-frontend-1 nginx -t` (`syntax is ok`, `test is successful`)
  - End-to-end API CRUD via `http://127.0.0.1/health`, `/api/auth/register`, `/api/auth/login`, `/api/tasks` (confirmed `postgres` on first read and `redis-cache` on subsequent read)
  - `./verify.sh -c verify.env --suite lab1 -v` → **9/9 PASS (18/18 pts)**

### Lab 2 — Local Registry & Multipass VM Deployment
- **Implemented / Configured:**
  - Local registry container `ssed-registry` (`registry:2`) on `localhost:5000`
  - Versioned images `localhost:5000/ssed-frontend:1.0.0` and `localhost:5000/ssed-backend:1.0.0` pushed to registry
  - Multipass Ubuntu 22.04 LTS VM `ssed-vm` (`10.97.0.27`) with Docker installed, host registry `10.97.0.1:5000` configured, UFW enabled allowing only `22/tcp` (`OpenSSH`) and `80/tcp`
  - Containers running inside VM: `10.97.0.1:5000/ssed-frontend:1.0.0` (`0.0.0.0:80->80/tcp`), `10.97.0.1:5000/ssed-backend:1.0.0` (`3000/tcp` internal), `postgres:16-alpine` (`5432/tcp` internal), `redis:7-alpine` (`6379/tcp` internal)
  - `verify.env` updated with `VM_PUBLIC_IP="10.97.0.27"` and `VM_SSH_KEY="$HOME/.ssh/multipass_id_rsa"`
- **Commands Executed & Verified:**
  - `curl.exe -i http://10.97.0.27/health` → `HTTP/1.1 200 OK {"status":"ok","postgres":"ok","redis":"ok"}`
  - `multipass exec ssed-vm -- sudo ufw status verbose`
  - `./verify.sh -c verify.env --suite lab2 -v` → **5/5 PASS (12/12 pts)**

### Lab 3 — Terraform Declarative IaC
- **Implemented Files:**
  - `terraform/main.tf` (`kreuzwerker/docker` `~> 3.0`, `docker_network.lab3_network`, `docker_image.nginx` pinned to `nginx:1.27-alpine`, `docker_container.lab3_app` on port `8088:80` with `environment`, `project`, `managed-by`, and `lab` labels, `output "app_url"`)
  - `terraform/destroy.log` (teardown evidence)
- **Commands Executed & Verified:**
  - `terraform fmt -recursive`, `terraform init`, `terraform validate` (`Success! The configuration is valid.`)
  - `terraform plan`, `terraform apply -auto-approve` (`3 added`), `terraform output` (`app_url = "http://localhost:8088"`), `terraform state list` (3 resources)
  - Idempotency test: `terraform plan -detailed-exitcode` → exit code `0` (`No changes`)
  - Minor modification test: added `lab = "lab3-iac"` label, verified plan replacement (`1 to add, 1 to destroy`), applied
  - Teardown: `terraform destroy -auto-approve -no-color | Out-File -FilePath destroy.log -Encoding utf8` (`Destroy complete! Resources: 3 destroyed.`)
  - Set `TF_EXPECT_DESTROYED=true` in `verify.env`
  - `./verify.sh -c verify.env --suite lab3 -v` → **5/5 non-skipped PASS (`TC3.5` skipped due to `TF_EXPECT_DESTROYED=true`)**

### Lab 4 — Kubernetes Deployment, Service & Chaos Self-Healing
- **Implemented Files:**
  - `k8s/app.yaml` (`postgres`, `redis`, `ssed-backend` Deployment + `ClusterIP` Services `ssed-backend-svc` & `backend`, `ssed-frontend` Deployment with `3` replicas + `NodePort` Service `ssed-frontend-svc` on `30080`)
  - Cluster `ConfigMap` (`postgres-init`) and `Secret` (`taskflow-secret`) provisioned directly in Minikube (`default` namespace)
- **Commands Executed & Verified:**
  - `minikube start`
  - `kubectl get deployments,pods,services` (3/3 `ssed-frontend` Running & Ready, `ssed-backend` 1/1 Ready)
  - `./verify.sh -c verify.env --suite lab4 --allow-destructive -v` → **7/7 PASS (20/20 pts)**, including live pod deletion self-healing (`TC4.6` recovered 3 ready replicas in `9s`) and HTTP traffic over port-forward (`TC4.7`)

### Lab 5 — Helm Chart Packaging & Release Lifecycle
- **Implemented Files:**
  - `helm/ssed-makeup/Chart.yaml` (`apiVersion: v2`, `name: ssed-makeup`, `version: 0.1.0`, `appVersion: "1.0.0"`)
  - `helm/ssed-makeup/values.yaml` (`replicaCount: 3`, `image.repository: localhost:5000/ssed-frontend`, `image.tag: "1.0.0"`, `service.type: NodePort`, `service.port: 80`, `service.targetPort: 80`)
  - `helm/ssed-makeup/templates/deployment.yaml` & `helm/ssed-makeup/templates/service.yaml`
  - Version 2.0.0 frontend UI badge (`frontend/src/main.jsx` updated to `VERSION 2.0`), image `localhost:5000/ssed-frontend:2.0.0` built and loaded into Minikube
- **Commands Executed & Verified:**
  - `helm lint --strict ./helm/ssed-makeup` (`0 chart(s) failed`)
  - `./verify.sh -c verify.env --suite lab5 --allow-destructive -v` → **6/6 PASS (18/18 pts)** (ephemeral sandbox install Revision `1` (`1.0.0`) → atomic upgrade Revision `2` (`2.0.0`) → rollback to Revision `1` creating Revision `3` (`1.0.0`) → uninstall with `0` orphan resources)
  - `helm list -A` verified clean (no leftover releases)

### Lab 6 — Prometheus & Grafana Observability + Incident Simulation
- **Implemented Files:**
  - `monitoring/docker-compose.yml` (`prom/prometheus:v3.17.0` on `9090`, `grafana/grafana:13.4.0` on `3000`, `prom/node-exporter:v1.9.1` on `9100`, `gcr.io/cadvisor/cadvisor:v0.49.1` on `8085`, joined to `ssed-ese-mock_taskflow-network`)
  - `monitoring/prometheus.yml` (scrapes `prometheus`, `node-exporter:9100`, `cadvisor:8080`, `backend:3000/metrics`)
  - `monitoring/alerts.yml` (`BackendDown` using `up{job="backend"} == 0` for `1m`; `HighRequestLatency` using `histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le)) > 1` for `2m`)
  - `monitoring/grafana/provisioning/datasources/prometheus.yml`
  - `monitoring/grafana/provisioning/dashboards/dashboards.yml`
  - `monitoring/grafana/dashboards/taskflow-dashboard.json` (5-panel dashboard: `Request Throughput`, `Request Latency (P95)`, `HTTP Errors`, `CPU Usage (%)`, `Memory Usage (Bytes)`)
- **Commands Executed & Verified:**
  - `docker exec prometheus promtool check rules /etc/prometheus/alerts.yml` (`SUCCESS: 2 rules found`)
  - `docker compose -f monitoring/docker-compose.yml up -d` (all 4 scrape targets `up`)
  - Incident simulation: stopped `backend` via `docker compose stop backend`, observed `BackendDown` alert transition to `pending` in `/api/v1/alerts`, verified `REQUIRE_FIRING_ALERT=true ./verify.sh -c verify.env --suite lab6 -v` (**5/5 PASS**), restored backend via `docker compose start backend` (`up{job="backend"} == 1` and alerts cleared)
  - `./verify.sh -c verify.env --suite lab6 -v` → **5/5 PASS (17/17 pts)**

---

## 3. Evidence & Generated Reports

- Verification JSON & JUnit outputs (gitignored locally): `report.json`, `junit.xml`
- Terraform teardown log: `terraform/destroy.log`
- Live endpoints verified during run:
  - Lab 1 Nginx Reverse Proxy: `http://127.0.0.1:80`
  - Lab 2 Multipass VM: `http://10.97.0.27:80`
  - Lab 2 Local Registry: `http://localhost:5000/v2/_catalog`
  - Lab 4 Kubernetes NodePort: `http://localhost:30080` / port-forward `:80`
  - Lab 6 Prometheus: `http://127.0.0.1:9090`
  - Lab 6 Grafana: `http://127.0.0.1:3000`
  - Lab 6 cAdvisor: `http://127.0.0.1:8085/metrics`
  - Lab 6 Node Exporter: `http://127.0.0.1:9100/metrics`

## 4. Remaining Limitations

1. **Host Port `3000` Overlap in Combined `--suite all` Run:** `TC1.7` checks `127.0.0.1:3000` on the host, while Lab 6 requires Grafana on host port `3000`. Individually, Lab 1 passes `9/9` (`18/18`) when Grafana is stopped, and Lab 6 passes `5/5` (`17/17`) when Grafana is running.
2. **Kubernetes Secret & Init ConfigMap:** `k8s/app.yaml` intentionally references `taskflow-secret` and `postgres-init` rather than embedding credentials in Git-tracked YAML. On a brand-new cluster, create them before applying `k8s/app.yaml` (documented in `README.md`).
3. **Windows Git Bash Path Requirement:** Running `verify.sh` on Windows must use Git Bash login shell (`bash.exe -l`) or WSL2 so GNU `find` precedes Windows `System32\find.exe`.
