# Practical Lab Manual: End-to-End DevOps Deployment & Observability (Localhost Edition)

* **Course:** AI316B – Software System Engineering and DevOps (B.Tech, 5th Semester)
* **Base Application Repository:** https://github.com/atindeRR/SSED-ESE-Mock
* **Application:** TaskFlow (React + Express + PostgreSQL + Redis)
* **Execution Environment:** 100% Localhost

**General Instructions:** Clone the repository and inspect the `frontend/` and `backend/` structure before starting. Complete the six labs in sequence. For every lab, commit your configuration files, capture terminal/UI verification screenshots, answer the written conceptual questions, and validate your work using the included `./verify.sh` script (run it from the repository root). Edit `verify.env` whenever your local names, VM details, or ports differ from the defaults listed in Section 3.

---

## 1. Localhost Lab Setup & Requirements

### Hardware & OS Requirements
* **CPU:** 4+ cores with hardware virtualization (**Intel VT-x / AMD-V** enabled in BIOS)
* **RAM:** 8 GB minimum | **16 GB recommended** (for running Docker, Minikube/Kind, VM, and Monitoring concurrently)
* **Storage:** 30–50 GB free SSD space
* **OS:** **Ubuntu 22.04 / 24.04 LTS** (native recommended), Windows 11 with **WSL2 (Ubuntu)** + Docker Desktop, or macOS

### Installed Software & Tech Stack
1. **Core Dev Tools:** `git`, Node.js (LTS v20/v22+), VS Code (Docker, Kubernetes, Terraform, YAML extensions)
2. **Containerization & Reverse Proxy (Labs 1–2):** Docker Engine + Docker Compose v2 (`docker compose`), Nginx, Local OCI Registry (`registry:2` on `localhost:5000`)
3. **Local Virtualization & IaC (Labs 2–3):** Canonical **Multipass** (recommended) or **VirtualBox**, HashiCorp **Terraform CLI (v1.9+)** with `kreuzwerker/docker` (or `terra-farm/virtualbox` / `dmacvicar/libvirt`) provider
4. **Local Kubernetes & Helm (Labs 4–5):** **Minikube** (`--driver=docker`) or **Kind**, `kubectl`, **Helm v3+**
5. **Observability Stack (Lab 6 — Docker Images):** `prom/prometheus`, `grafana/grafana`, `prom/node-exporter`, `gcr.io/cadvisor/cadvisor`
6. **Verification Script Dependencies:** GNU Bash 4.3+, `curl`, `jq`, `openssh-client`, and an optional load generator (`hey`, `ab`, or `wrk`) for Lab 6

### Standardized Localhost Port Allocation Plan
Follow this port map to avoid port collisions across labs:

| Service / Component | Localhost Port | Access Scope |
| :--- | :--- | :--- |
| **Nginx Reverse Proxy (Lab 1)** | `80` (or `8080`) | External entry point on `localhost` (`NGINX_URL`) |
| **App Frontend (Lab 1)** | `3001` (optional direct host mapping; avoid `3000`, reserved for Grafana on the host) | Proxied behind Nginx |
| **App Backend API (Lab 1)** | `3000` (internal only — **not** published to host) | Internal Docker bridge network only |
| **App PostgreSQL (Labs 1–2)** | `5432` (internal only — **not** published to host) | Internal Docker bridge network only |
| **App Redis (Labs 1–2)** | `6379` (internal only — **not** published to host) | Internal Docker bridge network only |
| **Local Docker Registry (Lab 2)** | `5000` | `localhost:5000/<image>:<tag>` |
| **Local VM App Endpoint (Lab 2)** | `<VM-IP>:80` | Private Multipass/VirtualBox subnet |
| **Kubernetes Service (Labs 4–5)** | `30080` (NodePort) / `8081` (port-forward) | `http://localhost:30080` |
| **Grafana UI (Lab 6)** | `3000` | `http://localhost:3000` |
| **Prometheus UI & API (Lab 6)** | `9090` | `http://localhost:9090` |
| **cAdvisor Metrics (Lab 6)** | `8085` | Scraped by Prometheus (maps to container port `8080`) |
| **Node Exporter Metrics (Lab 6)** | `9100` | Scraped by Prometheus |

> The backend's default port is `3000` (`backend/src/config.js`, `.env.example`, and `frontend/nginx.conf` all use it). It is never published to the host, so it does not collide with Grafana's host port `3000` in Lab 6.

### Pre-Lab Checklist
* Add your Linux user to the `docker` group (`sudo usermod -aG docker $USER`) and re-login. Verify with `docker run --rm hello-world` and `docker compose version`.
* Prepare the `.env` file for the application:
  ```bash
  cp .env.example .env
  ```
  `.env.example` defines PostgreSQL credentials, `DATABASE_URL`, `REDIS_URL`, `JWT_SECRET`, and `PORT=3000`. Do not commit `.env` (it is already listed in `.gitignore`).
* Configure `/etc/docker/daemon.json` with `{"insecure-registries": ["localhost:5000", "host.docker.internal:5000"]}` on the host (on Windows/macOS Docker Desktop use **Settings → Docker Engine**), and restart Docker. For Lab 2's VM, also add `<HOST_IP>:5000` to the **VM's** `insecure-registries` so the VM can pull from the host registry.
* Start the local registry container on port `5000` before Lab 2:
  ```bash
  docker run -d -p 5000:5000 --name local-registry registry:2
  docker ps --filter name=local-registry
  ```

---

## 2. Lab Assignments

### Lab 1: Multi-Container Networking & Reverse Proxy (Docker Compose & Nginx)

**Objective:** Containerize the frontend and backend services of TaskFlow, isolate their internal communication on a custom bridge network, and expose the application securely through an Nginx reverse proxy.

**Tasks:**
1. **Service Containerization:** Create container build definitions (`Dockerfile`) for both the `frontend` and `backend` components.
   * The backend listens on container port `3000` by default. Install dependencies with `npm install` (the project intentionally has no lockfile, so avoid `npm ci`).
   * TaskFlow also requires PostgreSQL and Redis at runtime: use official images (e.g., `postgres:16-alpine`, `redis:7-alpine`) and mount `./backend/db/init.sql` into `postgres` at `/docker-entrypoint-initdb.d/init.sql`. Compose service names must match the hosts in `.env` (`postgres` and `redis`) or the backend will keep waiting for them.
   * The starter `frontend/nginx.conf` serves the built UI on container port `80` and proxies `/api/` and `/health` to `backend:3000`. You may use it (adding the missing forwarding headers below) or serve the frontend another way and place your own Nginx container in front.
2. **User-Defined Bridge Network:** Design `./docker-compose.yml` (repository root) so the services run on a single **user-defined bridge network**.
   * Define an explicit top-level network with `driver: bridge` (e.g., `app-net`) and attach both `frontend` and `backend` to it.
   * Use the default Compose service names `frontend` and `backend` (edit `verify.env` if you choose different names).
   * Ensure the frontend communicates with the backend using Docker's built-in service-name DNS resolution (`backend:3000`), not hardcoded IP addresses.
   * Do **not** publish any `ports:` for the `backend` service (or for `postgres`/`redis`); keep them reachable only on the internal bridge network.
   * Declare `depends_on` on `frontend` for `backend` (and start the backend after `postgres`/`redis` are ready), and set a `restart:` policy on both `frontend` and `backend`.
3. **Nginx Reverse Proxy Setup:** Configure Nginx as a reverse proxy in front of the application.
   * Make it reachable at `NGINX_URL` (default `http://127.0.0.1:80`) and route incoming traffic for `/` and `/api` to the application. If you expose the proxy on another host port, update `NGINX_URL` in `verify.env`.
   * Either topology works: publish the frontend container's Nginx directly on host port `80`, or run a dedicated proxy container on host port `80` and keep the frontend on the internal network (optionally publishing it on host port `3001` for direct debugging). Verification only needs the proxy reachable at `NGINX_URL`.
   * Forward original client metadata using these exact directives:
     ```nginx
     proxy_set_header Host $host;
     proxy_set_header X-Real-IP $remote_addr;
     proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
     proxy_set_header X-Forwarded-Proto $scheme;
     ```
   * Validate the Nginx configuration syntax (`nginx -t`) and reload without dropping connections.
   * Verification auto-detects any containerized Nginx (frontend container, a dedicated proxy container, or a standalone container). If your proxy is a specific container, you can set `NGINX_CONTAINER` in `verify.env` to its name/ID. If you use host Nginx instead of a container, run verification with sufficient privileges (e.g., `sudo`) so `nginx -t` can read the system configuration.

**Written Questions:**
1. Why is a user-defined bridge network preferred over the default bridge network for multi-service applications?
2. Explain how Nginx acts as a reverse proxy in your setup and state the purpose of forwarding original client headers to the backend.

---

### Lab 2: Container Image Publishing & VM Deployment (Local Registry & Local VM)

**Objective:** Package the TaskFlow application images for distribution via a container registry (`localhost:5000` or Docker Hub) and deploy them onto a separate Linux Virtual Machine instance.

**Tasks:**
1. **Registry Preparation & Publishing:**
   * Build versioned images (e.g., `1.0.0`, avoiding `:latest`) using the registry naming expected by `verify.env`: `localhost:5000/ssed-frontend:1.0.0` and `localhost:5000/ssed-backend:1.0.0` (edit `verify.env` if you use different names or Docker Hub).
   * Push both tagged images to your running local registry (`localhost:5000`) or a cloud registry.
2. **VM Deployment:**
   * Launch a local Ubuntu VM instance using **Multipass** (or **VirtualBox**) with Docker installed.
   * Configure the VM's firewall (`ufw`) to allow only SSH and the required inbound web port (`80`):
     ```bash
     sudo ufw allow OpenSSH
     sudo ufw allow 80/tcp
     sudo ufw enable
     ```
   * Do **not** publish the backend (`3000`), PostgreSQL (`5432`), or Redis (`6379`) ports on the VM. Docker-published ports bypass `ufw`, so leaving them unpublished is what keeps them unreachable. Only publish the web/Nginx port `80`.
   * Pull your published images from the registry onto the VM and run the application in detached mode (include PostgreSQL and Redis on the VM too, and pass `DATABASE_URL`/`REDIS_URL`/`JWT_SECRET`).
     * **Networking note:** inside the VM, `localhost:5000` refers to the VM itself, not your host. To pull images pushed to the host registry, add the host's reachable address/port to the VM's `insecure-registries` and pull using the host IP, e.g. `<HOST_IP>:5000/ssed-frontend:1.0.0`. Alternatively run the registry inside the VM and push from the host to `<VM_IP>:5000`. Keeping the registry on the host at `localhost:5000` is simplest for host-side verification; `docker ps` on the VM should show repository names `ssed-frontend:1.0.0` and `ssed-backend:1.0.0`.
   * Verify that the application is accessible from your host browser via the VM's IP address (`http://<VM_IP>`).
   * Before running Lab 2 checks, fill `VM_PUBLIC_IP`, `VM_SSH_USER`, and `VM_SSH_KEY` in `verify.env`. Use an absolute key path (for example `VM_SSH_KEY="$HOME/.ssh/id_ed25519"`); do not use `~` inside quotes.

**Written Question:** Outline the end-to-end steps required to move a locally built container image to a running state on a remote VM instance.

---

### Lab 3: Infrastructure Provisioning as Code (Terraform)

**Objective:** Replace manual setup by defining, provisioning, modifying, and destroying the application's infrastructure declaratively using Terraform.

**Tasks:**
1. **Declarative Infrastructure Definition:** Write Terraform configuration files (`.tf`) inside `./terraform` using a local provider (`kreuzwerker/docker`, `terra-farm/virtualbox`, or `dmacvicar/libvirt`) to provision the TaskFlow infrastructure. Include:
   * a `provider` block (e.g., `docker`/`virtualbox`/`libvirt`),
   * a compute/container resource (e.g., `docker_container`),
   * a networking/firewall resource (e.g., `docker_network`),
   * labels/tags (e.g., `labels = { ... }` or a `labels` block), and
   * an `output` block whose name contains `url`, `endpoint`, `ip`, or `port` (e.g., `output "app_url"`) and exposes the access endpoint.
   * Format all HCL before verification: `terraform fmt -recursive`.
2. **Provisioning Workflow:**
   * Initialize the Terraform working directory and download provider plugins (`terraform init`).
   * Generate and review an execution plan before making changes (`terraform plan`).
   * Apply the configuration and inspect the output values (`terraform apply`, `terraform output`).
3. **State & Idempotency Test:**
   * Inspect the generated state file (`terraform state list`) and re-run `terraform plan -detailed-exitcode` without changes to verify idempotency (zero drift; exit code `0`).
   * Make one minor modification (e.g., updating a label/tag), review the plan diff, and apply it.
   * Keep `.terraform/` and `*.tfstate` out of Git; the root `.gitignore` is already configured for this.
4. **Teardown:** Cleanly destroy all provisioned resources once verification is complete and save the destroy output log:
   ```bash
   terraform -chdir=./terraform destroy 2>&1 | tee ./terraform/destroy.log
   ```
   Then set `TF_EXPECT_DESTROYED=true` in `verify.env` before running Lab 3 verification. If you leave resources running instead, keep `TF_EXPECT_DESTROYED=false` and ensure state tracks the live resources with zero plan drift.

**Written Questions:**
1. Explain how Terraform supports declarative infrastructure provisioning and describe the roles of providers and the state file.
2. What happens during each of the four core Terraform lifecycle stages (`init`, `plan`, `apply`, `destroy`)?

---

### Lab 4: Container Orchestration with Kubernetes (Deployment & Service)

**Objective:** Deploy the containerized TaskFlow application onto your local Kubernetes cluster (Minikube or Kind) using declarative manifests and expose it via a Service.

**Tasks:**
1. **Deployment Manifest:** Author Kubernetes Deployment manifest(s) in `./k8s`.
   * Configure at least **3 replicas** for the stateless frontend tier.
   * Define clear labels, matching selectors, and Pod container templates referencing your published image(s) and container ports.
   * Default names expected by `verify.env`: namespace `default`, Deployment `ssed-frontend`, frontend Service `ssed-frontend-svc`, backend Service `ssed-backend-svc`. Keep these names or update `verify.env` to match your manifests.
   * Make the image available to the cluster: use `minikube image load localhost:5000/ssed-frontend:1.0.0` (and the backend image), `kind load docker-image ...`, or push to a registry reachable from the cluster. Set `imagePullPolicy: IfNotPresent` when using locally loaded tags.
2. **Service Manifest:** Author Kubernetes Service manifest(s) to expose the deployed Pods.
   * Connect the Service to the Deployment Pods using label selectors.
   * Map the Service port to the container's target port using `ClusterIP` for internal backend communication and `NodePort` or `LoadBalancer` for external frontend exposure.
3. **Resilience Verification:**
   * Apply the manifests (`kubectl apply -f ./k8s`) and confirm all Pods reach a healthy `Running` and `Ready` state.
   * Manually delete one running Pod and observe Kubernetes automatically recreating a replacement to maintain 3 replicas.
   * Access the application through the Service endpoint (NodePort or port-forward, e.g. `kubectl port-forward svc/ssed-frontend-svc 8081:80`). You can optionally set `K8S_SERVICE_URL` in `verify.env`; otherwise verification tests through a temporary port-forward.

**Written Question:** Explain the exact purpose of the following fields in your manifests: `apiVersion`, `kind`, `metadata`, `spec`, `replicas`, `selector`, `template`, Service `type`, `port`, and `targetPort`.

---

### Lab 5: Application Release Management with Helm Charts

**Objective:** Package the TaskFlow Kubernetes manifests into a reusable Helm chart and execute a complete versioned release lifecycle.

**Tasks:**
1. **Chart Creation & Parameterization:**
   * Create a custom Helm chart in `./helm/ssed-makeup`.
   * Convert your static Kubernetes manifests from Lab 4 into parameterized Go templates where the image tag, replica count, and service port are driven from `values.yaml`.
   * The verification script overrides these exact keys, so use them in `values.yaml` and reference them in templates:
     * `image.tag` (e.g., `{{ .Values.image.tag }}`),
     * `replicaCount` (e.g., `replicas: {{ .Values.replicaCount }}`), and
     * `service.port` (e.g., `port: {{ .Values.service.port }}`).
   * Set `image.repository` to the same image name you made available to the cluster in Lab 4 (e.g., `localhost:5000/ssed-frontend`), since the lifecycle test only overrides `image.tag`.
   * Do not hardcode `metadata.namespace`; use the Helm release namespace. Ensure `Chart.yaml` has proper metadata (`apiVersion: v2`, `name`, `description`, `type`, `version`, `appVersion`) and that `helm lint --strict ./helm/ssed-makeup` passes.
2. **Release Lifecycle Execution:**
   * **Install:** Ensure the image for tag `1.0.0` is loaded/pullable in the cluster. Deploy Version `1.0.0` as a named Helm release (default expected release name `ssed-release`) and verify it is recorded as **Revision 1**.
   * **Upgrade:** Make a visible UI change, build and push Version `2.0.0`, make that tag available to the cluster (`minikube image load` / push), and upgrade the release using the new tag. Confirm **Revision 2** is active.
   * **Rollback:** Simulate a defect in Version `2.0.0`. Inspect release history (`helm history`) and roll back to Revision 1. Verify the live app reverts to Version `1.0.0` and note that rollback creates a new monotonic revision (Revision 3) rather than overwriting Revision 1.
   * **Uninstall:** Remove the release cleanly and confirm all associated Deployments, Pods, and Services are deleted.
   * The verification script can also run this entire lifecycle automatically in a temporary namespace when `--allow-destructive` is passed. Tags default to `HELM_V1_TAG=1.0.0` and `HELM_V2_TAG=2.0.0` in `verify.env`.

**Written Question:** Explain how Helm manages application releases across `install`, `upgrade`, `rollback`, and `uninstall` operations, and describe what happens to revision numbering during a rollback.

---

### Lab 6: Observability, Alerting & Dashboards (Prometheus & Grafana)

**Objective:** Implement a local monitoring stack for TaskFlow to detect latency spikes and failures using Prometheus and Grafana.

**Tasks:**
1. **Metrics Collection with Prometheus:**
   * Deploy Prometheus on `localhost:9090` to scrape metrics from host/container exporters (`node-exporter` on `9100`, `cadvisor` on `8085`) and application endpoints.
   * The TaskFlow backend exposes Prometheus metrics at `GET /metrics` (for example `http_requests_total` and `http_request_duration_seconds_bucket`/`_sum`/`_count`) plus `GET /health`. Scrape `backend:3000/metrics` (make sure the Prometheus container shares a Docker network with the backend, e.g. by joining the Compose network) or another reachable address.
   * Verify in the Prometheus UI (or `/api/v1/targets`) that all configured targets are `UP` (at least 2 UP targets are required) and query live metrics with PromQL.
2. **Alert Configuration:**
   * Define at least two alerting rules in `./monitoring/alerts.yml`: one for **elevated response time / slow responses** (e.g., using `http_request_duration_seconds` or a name/query containing `latency`/`slow`/`duration`) and one for **service downtime or increased HTTP error rate** (e.g., `up == 0` or `http_requests_total{status=~"5.."}`).
   * Mount the rules file into Prometheus and reference it in `rule_files` in `prometheus.yml` (for example `/etc/prometheus/alerts.yml`). Validate with `promtool check rules ./monitoring/alerts.yml` if installed.
3. **Visualization with Grafana:**
   * Deploy Grafana on `localhost:3000` and configure Prometheus as its data source. The default credentials expected by `verify.env` are `admin` / `admin`; update `GRAFANA_USER`/`GRAFANA_PASS` (or set `GRAFANA_API_TOKEN`) if you change them.
   * Build a custom dashboard with at least **4 panels**, each using a non-empty PromQL query: request throughput, response latency, HTTP error rate, and CPU/memory utilization.
4. **Incident Simulation:**
   * Generate load (using `hey`/`ab`/`wrk`) or intentionally stop/slow down the backend service.
   * Capture the live spike/drop on Grafana and verify the corresponding Prometheus alert transitions to `firing` (or `pending`). Set `REQUIRE_FIRING_ALERT=true` in `verify.env` before running verification if you want the script to enforce an active alert.

**Written Questions:**
1. Differentiate between **Prometheus** and **Grafana** in a monitoring architecture, clearly stating the primary responsibility of each.
2. Explain how **metrics**, **alerts**, and **dashboards** work together to detect, notify, and diagnose slow response times and intermittent failures in production.

---

## 3. Running the Automated Verification Script

Run all commands from the repository root (the relative paths in `verify.env` assume this). On Windows, use **WSL2 Ubuntu** or Git Bash.

1. Make the verification script executable:
   ```bash
   chmod +x verify.sh
   ```
2. Edit `verify.env` to match your local service names, VM IP/SSH credentials, registry tags, Helm keys, and ports.
3. Run verification for a specific lab (e.g., Lab 1) with verbose output:
   ```bash
   ./verify.sh -c verify.env --suite lab1 -v
   ```
4. Run the full end-to-end grading suite (including live K8s Pod chaos self-healing and Helm sandbox lifecycle tests) and export reports:
   ```bash
   ./verify.sh -c verify.env --suite all --allow-destructive --strict --json report.json --junit junit.xml
   ```

### Default `verify.env` Values and What to Change
`verify.env` is sourced by the script; command-line flags override it.

| Lab | Default expectation | Edit `verify.env` when… |
| :--- | :--- | :--- |
| **Lab 1** | `./docker-compose.yml`, services `frontend`/`backend`, backend internal port `3000`, proxy `http://127.0.0.1:80` serving `/api/`, `NGINX_CONTAINER` blank (auto-detect) | Your Compose filename, service names, proxy port, or Nginx container name differ |
| **Lab 2** | Images `localhost:5000/ssed-frontend:1.0.0` and `localhost:5000/ssed-backend:1.0.0`; `VM_PUBLIC_IP`/`VM_SSH_USER`/`VM_SSH_KEY` must be filled; `VM_RESTRICTED_PORTS="3000,3001,5432,6379"` | You use different image names/tags/registry, VM IP, SSH user/key path, or restricted ports |
| **Lab 3** | `./terraform`; `TF_EXPECT_DESTROYED=false`; destroy log at `./terraform/destroy.log` | You ran `terraform destroy` (set `TF_EXPECT_DESTROYED=true` and save the log) or used another directory |
| **Lab 4** | `./k8s`; namespace `default`; Deployment `ssed-frontend`; Services `ssed-frontend-svc` and `ssed-backend-svc`; min replicas `3`; `K8S_SERVICE_URL` blank (uses port-forward) | Your manifest names/namespace/replica count differ, or you want to test a direct NodePort URL |
| **Lab 5** | Chart `./helm/ssed-makeup`; release `ssed-release`; tags `1.0.0`/`2.0.0`; values keys `image.tag`, `replicaCount`, `service.port` | Your chart path, release name, tags, or values key names differ |
| **Lab 6** | Prometheus `http://127.0.0.1:9090`; rules `./monitoring/alerts.yml`; Grafana `http://127.0.0.1:3000` (`admin`/`admin`); `REQUIRE_FIRING_ALERT=false` | Your ports change, Grafana credentials change, or you are grading the live alert-firing simulation (`REQUIRE_FIRING_ALERT=true`) |

Notes:
* `--strict` enforces stricter static checks: base images in Dockerfiles must be pinned (no untagged images or `:latest`) and `.gitignore` must exclude Terraform state (the repository `.gitignore` already does).
* `--allow-destructive` enables the live tests that delete a Kubernetes Pod and install/upgrade/rollback/uninstall the Helm chart in a temporary namespace. The cluster must be running and both Helm image tags must be available to it.
* Tests needing unavailable prerequisites (e.g., Docker, Terraform, `kubectl`, Helm, or a configured VM/SSH key) are reported as `SKIP`; any `FAIL` makes the script exit non-zero.

---

## 4. Implementation & Operations Runbook (Completed Assignment)

### Project Overview & Architecture
TaskFlow is a full-stack task management application deployed across six progressive DevOps stages:
- **Application Tier:** React + Vite SPA (`frontend/`) served by Nginx (`1.27-alpine`), proxying `/api/` and `/health` to a Node.js + Express REST API (`backend/`, port `3000` internal), backed by PostgreSQL (`postgres:16-alpine`, `5432`) and Redis (`redis:7-alpine`, `6379`).
- **Reverse Proxy & Isolation (Lab 1):** Only Nginx port `80` is published on the host; `backend`, `postgres`, and `redis` communicate exclusively over the `taskflow-network` bridge network via Docker DNS.
- **Registry & VM Deployment (Lab 2):** Versioned images (`1.0.0`) are published to a local OCI registry (`localhost:5000`) and deployed onto an Ubuntu 22.04 Multipass VM protected by UFW (`22/tcp` and `80/tcp` only).
- **IaC (Lab 3):** `terraform/main.tf` provisions a Docker bridge network and version-pinned Nginx container (`http://localhost:8088`) using `kreuzwerker/docker`, verified for idempotency and cleanly torn down (`terraform/destroy.log`).
- **Kubernetes & Helm (Labs 4–5):** `k8s/app.yaml` deploys the full stack on Minikube with 3 frontend replicas (`ssed-frontend-svc` `NodePort:30080`) and internal `ClusterIP` services (`ssed-backend-svc`, `backend`). `helm/ssed-makeup/` packages the frontend tier with parameterized `image.tag`, `replicaCount`, and `service.port` supporting `1.0.0` → `2.0.0` → rollback (`rev 3`) → uninstall.
- **Observability (Lab 6):** `monitoring/docker-compose.yml` deploys `prom/prometheus:v3.17.0` (`9090`), `grafana/grafana:13.4.0` (`127.0.0.2:3000` so `127.0.0.1:3000` remains closed for Lab 1 `TC1.7` isolation checks while keeping Grafana on port `3000`), `prom/node-exporter:v1.9.1` (`9100`), and `gcr.io/cadvisor/cadvisor:v0.49.1` (`8085`) with provisioned Grafana datasource and 5-panel `TaskFlow Monitoring Dashboard`.

### Setup & Execution Commands

#### Environment Setup
```bash
cp .env.example .env
# Edit .env with local credentials before starting Lab 1
```

#### Lab 1: Docker Compose & Nginx
```bash
docker compose config
docker compose build
docker compose up -d
docker compose ps
docker compose logs --tail=50
docker exec ssed-ese-mock-frontend-1 nginx -t
curl -i http://127.0.0.1/health
```

#### Lab 2: Local Registry & Multipass VM
```bash
docker run -d -p 5000:5000 --name ssed-registry registry:2
docker build -t localhost:5000/ssed-frontend:1.0.0 ./frontend
docker build -t localhost:5000/ssed-backend:1.0.0 ./backend
docker push localhost:5000/ssed-frontend:1.0.0
docker push localhost:5000/ssed-backend:1.0.0

# Inside Multipass Ubuntu VM (configure insecure-registries for <HOST_IP>:5000 first)
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw enable
```

#### Lab 3: Terraform Lifecycle
```bash
terraform -chdir=./terraform fmt -recursive
terraform -chdir=./terraform init
terraform -chdir=./terraform validate
terraform -chdir=./terraform plan
terraform -chdir=./terraform apply -auto-approve
terraform -chdir=./terraform output
terraform -chdir=./terraform state list
terraform -chdir=./terraform plan -detailed-exitcode
terraform -chdir=./terraform destroy -auto-approve 2>&1 | tee ./terraform/destroy.log
```

#### Lab 4: Kubernetes (Minikube)
```bash
minikube start
minikube image load localhost:5000/ssed-backend:1.0.0
minikube image load localhost:5000/ssed-frontend:1.0.0
minikube image load localhost:5000/ssed-frontend:2.0.0

# Create non-tracked ConfigMap and Secret once per fresh cluster
kubectl create configmap postgres-init --from-file=backend/db/init.sql
kubectl create secret generic taskflow-secret --from-env-file=.env

kubectl apply -f ./k8s
kubectl get deployments,pods,services
```

#### Lab 5: Helm Chart Lifecycle
```bash
helm lint --strict ./helm/ssed-makeup
helm install ssed-release ./helm/ssed-makeup --set image.tag=1.0.0 --wait
helm upgrade ssed-release ./helm/ssed-makeup --set image.tag=2.0.0 --atomic --wait
helm history ssed-release
helm rollback ssed-release 1 --wait
helm uninstall ssed-release --wait
```

#### Lab 6: Prometheus & Grafana Monitoring
```bash
docker compose -f monitoring/docker-compose.yml up -d
docker exec prometheus promtool check rules /etc/prometheus/alerts.yml
docker compose -f monitoring/docker-compose.yml ps

# Incident simulation
docker compose stop backend
curl -s http://127.0.0.1:9090/api/v1/alerts
docker compose start backend
```

### Verification & Evidence
Run individual suites or the full suite from Git Bash (`bash -l`) or WSL2:
```bash
./verify.sh -c verify.env --suite lab1 -v
./verify.sh -c verify.env --suite lab2 -v
./verify.sh -c verify.env --suite lab3 -v
./verify.sh -c verify.env --suite lab4 --allow-destructive -v
./verify.sh -c verify.env --suite lab5 --allow-destructive -v
./verify.sh -c verify.env --suite lab6 -v
./verify.sh -c verify.env --suite all --allow-destructive --strict --json report.json --junit junit.xml
```
See the full verification summary and evidence log in [docs/lab-completion-report.md](docs/lab-completion-report.md) and teardown output in [terraform/destroy.log](terraform/destroy.log).

### Troubleshooting
- **Windows `find` conflict in `verify.sh`:** Run `verify.sh` inside a Git Bash login shell (`"C:\Program Files\Git\bin\bash.exe" -l`) or WSL2 so GNU `/usr/bin/find` is used instead of `C:\Windows\System32\find.exe`.
- **Port `3000` isolation (`TC1.7` vs Grafana):** `monitoring/docker-compose.yml` binds Grafana to `127.0.0.2:3000:3000` (configured in `verify.env` as `GRAFANA_URL="http://127.0.0.2:3000"`). This keeps Grafana on port `3000` while keeping `127.0.0.1:3000` closed so Lab 1 (`TC1.7`) and Lab 6 (`TC6.4`–`TC6.5`) both pass concurrently without altering `verify.sh`.
- **Windows Terraform offline provider cache:** On Windows, Terraform reads CLI config from `%APPDATA%\terraform.rc` (not `%USERPROFILE%\.terraformrc`). Copy `.terraformrc` to `%APPDATA%\terraform.rc` when using `provider-cache/`.
- **Minikube startup DNS delay:** After `minikube start`, pods may briefly restart until `kube-system/coredns` is ready; wait ~30s for `ssed-backend` and `ssed-frontend` to reach `1/1 Running`.

