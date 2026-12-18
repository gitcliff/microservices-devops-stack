# End 2 End Microservices — DevOps Stack

A portfolio-grade microservices e-commerce application with production-minded CI/CD, infrastructure-as-code on AWS (EKS), GitOps delivery via ArgoCD, full observability, and supply-chain security controls.

---

## Services

| Service         | Port | Description                     | Language   |
| --------------- | ---- | ------------------------------- | ---------- |
| frontend        | 3000 | React + TypeScript SPA (MUI)    | TypeScript |
| gateway         | 3001 | API gateway / reverse proxy     | TypeScript |
| auth            | 3002 | Authentication and JWT issuance | TypeScript |
| product-service | 3003 | Product catalog                 | TypeScript |
| order-service   | 3004 | Order processing                | JavaScript |
| orders          | 3005 | Order management                | TypeScript |
| user-service    | 3006 | User profiles                   | TypeScript |

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│  GitHub Actions CI/CD                                               │
│  ┌──────────────┐  ┌─────────────────┐  ┌───────────────────────┐   │
│  │ PR Validation │  │ Build & Publish │  │ Infra Deploy/Validate│   │
│  │ (9 gates)     │  │ (ECR + attest)  │  │ (Terraform)          │   │
│  └──────────────┘  └────────┬────────┘  └───────────────────────┘   │
│                              │                                      │
│                     ┌────────▼────────┐                             │
│                     │ Update K8s      │                             │
│                     │ manifests       │                             │
│                     └────────┬────────┘                             │
└──────────────────────────────┼──────────────────────────────────────┘
                               │
                     ┌─────────▼─────────┐
                     │  ArgoCD (GitOps)  │
                     └─────────┬─────────┘
                               │
              ┌────────────────▼────────────────┐
              │        Amazon EKS Cluster       │
              │  ┌───────┐ ┌────────┐ ┌───────┐ │
              │  │Kyverno│ │ExtSec  │ │Backup │ │
              │  │Policy │ │Operator│ │Vault  │ │
              │  └───────┘ └────────┘ └───────┘ │
              │  ┌──────────────────────────────┐│
              │  │  kube-prometheus-stack       ││
              │  │  Prometheus │ Grafana │ Tempo││
              │  └──────────────────────────────┘│
              │  ┌──────────────────────────────┐│
              │  │  Application services (7)    ││
              │  └──────────────────────────────┘│
              └──────────────────────────────────┘
```

---

## CI/CD Architecture

### Six-workflow model

| Workflow               | Trigger                          | Purpose                                              |
| ---------------------- | -------------------------------- | ---------------------------------------------------- |
| `pr-validation.yml`    | Pull requests to main            | 9-gate quality and security check (no credentials)   |
| `build-publish.yml`    | Push to main / manual            | Build, scan, publish to ECR, attest, update manifests|
| `infra-validation.yml` | Manual dispatch                  | Terraform fmt, validate, security scan, plan         |
| `infra-deploy.yml`     | Manual / scheduled (Mon 06 UTC)  | Terraform plan + apply with approval gate            |
| `dast-scan.yml`        | After build-publish / manual     | OWASP ZAP dynamic scans (API + frontend)             |
| `trivy-rescan.yml`     | Daily 06:00 UTC / manual         | Rescan deployed images for newly disclosed CVEs      |

### PR validation gates

```mermaid
flowchart TD
    PR[Pull Request] --> PV[PR Validation workflow]
    PV --> GL[Gitleaks secret scan]
    PV --> LB[Lint + build]
    PV --> UT[Unit tests + coverage]
    PV --> FS[Trivy filesystem scan]
    PV --> DB[Docker build + image scan]
    PV --> IT[Integration smoke tests]
    PV --> SA[Semgrep SAST]
    PV --> DS[Snyk dependency scan]
    PV --> SQ[SonarQube quality gate]
    GL & LB & UT & FS & DB & IT & SA & DS & SQ --> GG{PR Gate}
    GG -->|pass| MG[Merge to main]
```

### Build & publish pipeline

```mermaid
flowchart TD
    MG[Merge to main] --> BP[Build, Scan & Publish workflow]
    BP --> BSS[Build image matrix x7]
    BSS --> SBOM[Generate CycloneDX SBOM]
    SBOM --> VG{Vulnerability gate\nHIGH/CRITICAL}
    VG -->|fail| BLOCK[Block — no publish]
    VG -->|pass| SAVE[Save image archive]
    SAVE --> PUB[Publish to Amazon ECR]
    PUB --> ATT[Cosign attestations\nSLSA provenance + SBOM]
    ATT --> UM[Update K8s manifests\nwith image digests]
    UM --> RS[Release summary]
```

**Why separate PR and publish workflows?** PR validation runs untrusted contributor code. Mixing AWS credentials into that workflow risks secret exposure. The publishing workflow runs only on trusted, merged code.

---

## Build & Publish Workflow

### Triggers

- **Automatic:** every merge to `main`
- **Manual:** `workflow_dispatch` from the GitHub Actions UI

### Job sequence

```
build-scan-sbom  (matrix x 7 services, parallel)
       │
       ▼  all must pass
    publish      (matrix x 7 services, parallel)
       │
       ▼
  update-manifests  (digest → Kustomize overlay)
       │
       ▼  always
  release-summary
```

### What each job does

**`build-scan-sbom`**

1. Checks out the trusted source revision.
2. Builds the production Docker image.
3. Generates a CycloneDX JSON SBOM from the final image (retained regardless of gate result).
4. Runs the Trivy vulnerability gate — blocks publication on HIGH or CRITICAL findings.
5. Saves the scanned image as a tar archive and uploads it as an artifact.

**`publish`**

1. Downloads the exact pre-scanned archive (no rebuild).
2. Authenticates to AWS via OIDC (no long-lived keys).
3. Logs in to Amazon ECR and pushes the SHA-tagged image.
4. Generates SLSA build provenance attestation via cosign keyless signing.
5. Signs and pushes SBOM attestation as an OCI referrer artifact.
6. Captures and records the image digest.

**`update-manifests`**

- Updates Kustomize dev overlay (`k8s/overlays/dev/kustomization.yaml`) with published image digests, triggering ArgoCD sync.

**`release-summary`**

- Always runs; writes a structured digest table to the workflow summary.

---

## Infrastructure (Terraform)

All AWS infrastructure is managed via Terraform modules in the `Infrastructure/` directory.

### Modules

| Module             | Description                                                     |
| ------------------ | --------------------------------------------------------------- |
| `vpc`              | VPC with public/private subnets, NAT Gateway, VPC Flow Logs     |
| `eks`              | Amazon EKS 1.31 cluster with managed node groups, IRSA, EBS CSI |
| `ecr`              | ECR repositories with KMS encryption, immutable tags, OIDC push |
| `argocd`           | ArgoCD GitOps platform (Helm)                                   |
| `monitoring`       | kube-prometheus-stack — Prometheus, Grafana, AlertManager (Helm)|
| `kyverno`          | Policy admission controller for image attestation verification  |
| `external-secrets` | External Secrets Operator backed by AWS Secrets Manager         |
| `backup`           | AWS Backup vault and plan for EBS volume snapshots              |

### Security highlights

- KMS encryption for all resources (VPC Flow Logs, EKS secrets, ECR, Secrets Manager)
- VPC default security group restricted to deny all traffic
- EKS private endpoint access, public access disabled
- All control-plane log types enabled (api, audit, authenticator, controllerManager, scheduler)
- OIDC provider for IAM Roles for Service Accounts (IRSA)
- GitHub Actions OIDC trust for keyless ECR push (no stored AWS keys)

### Infrastructure CI/CD

**Validation** (`infra-validation.yml`):

```
fmt  →  validate + TFLint  →  Checkov security scan  →  Speculative plan
```

**Deployment** (`infra-deploy.yml`):

```
plan  →  environment approval gate  →  apply
```

Weekly drift detection runs on Mondays at 06:00 UTC.

---

## Kubernetes & GitOps

### Manifest structure

```
k8s/
├── base/
│   ├── services/          # Per-service deployments and services
│   ├── postgres/          # PostgreSQL StatefulSet
│   ├── otel-collector/    # OpenTelemetry Collector
│   ├── tempo/             # Tempo distributed tracing
│   ├── storage/           # PersistentVolumeClaims
│   └── security/
│       ├── rbac/              # ServiceAccount + Role + RoleBinding per service
│       └── network-policies/  # NetworkPolicy per service (least-privilege)
└── overlays/
    ├── dev/               # Dev environment patches + image refs
    └── prod/              # Prod environment patches
```

### ArgoCD

The `argocd/` directory defines:

- **App-of-Apps pattern** (`app-of-apps.yaml`) — single root application deploys all child apps
- **Environment apps** (`boutique-dev.yaml`, `boutique-prod.yaml`) — per-environment configurations
- **Per-service apps** (`apps/`) — individual application definitions

ArgoCD watches the K8s manifests. When `build-publish.yml` updates image digests in the dev overlay, ArgoCD automatically syncs the new images to the cluster.

### Kyverno policies

Kyverno verifies image attestations before admitting workloads:

- **SLSA build provenance** — validates cosign-signed provenance attestations
- **Image source verification** — ensures images originate from the trusted ECR registry
- Runs in audit mode by default; switchable to enforce

### RBAC

Every workload (7 app services + postgres, otel-collector, tempo) runs with a **dedicated ServiceAccount**:

- `automountServiceAccountToken: false` — no K8s API token mounted (none of these services need it)
- Empty `Role` + `RoleBinding` per service — ensures every pod has a non-default identity for audit trails and future policy enforcement
- Combined with existing pod security contexts (`runAsNonRoot`, `readOnlyRootFilesystem`, `drop: ["ALL"]`)

### NetworkPolicies

Least-privilege network segmentation enforced per service. All traffic not explicitly allowed is denied.

```
                    ┌─────────────────┐
                    │ ingress-nginx   │
                    └───────┬─────────┘
                            │
                 ┌──────────▼──────────┐
                 │  frontend  :3000    │
                 └──────────┬──────────┘
                            │
                 ┌──────────▼──────────┐
                 │  gateway   :3001    │
                 └──┬────┬────┬────┬───┘
                    │    │    │    │
        ┌───────────┘    │    │    └───────────┐
        ▼                ▼    ▼                ▼
   ┌─────────┐  ┌────────────────┐  ┌──────────────┐
   │auth:3002│  │product-svc:3003│  │user-svc:3006 │
   └────┬────┘  └───┬──▲────▲───┘  └──────┬───────┘
        │           │  │    │              │
        │    ┌──────┘  │    │              │
        │    │  ┌──────┘    │              │
        │    │  │    ┌──────┘              │
        ▼    ▼  │    │                     ▼
   ┌─────────────────────────────────────────────┐
   │              postgres :5432                  │
   └─────────────────────────────────────────────┘
```

| Service | Ingress from | Egress to |
|---|---|---|
| frontend | ingress-nginx, monitoring | gateway, otel-collector, DNS |
| gateway | frontend, ingress-nginx, monitoring | auth, product-service, order-service, user-service, otel-collector, DNS |
| auth | gateway, monitoring | postgres, otel-collector, DNS |
| product-service | gateway, order-service, orders, monitoring | postgres, otel-collector, DNS |
| order-service | gateway, monitoring | product-service, postgres, otel-collector, DNS |
| orders | monitoring | product-service, postgres, otel-collector, DNS |
| user-service | gateway, monitoring | postgres, otel-collector, DNS |
| postgres | auth, product-service, order-service, orders, user-service, self, monitoring | DNS only |
| otel-collector | all app services, monitoring | tempo, DNS |
| tempo | otel-collector, monitoring | DNS only |

**Design notes:**
- Cross-namespace rules (DNS, Prometheus, ingress) use `namespaceSelector` without `podSelector` to avoid Kustomize `commonLabels` injection
- Postgres allows self-ingress for StatefulSet inter-replica traffic
- All pods retain DNS egress to `kube-system` on port 53

---

## Observability

### Stack

| Component          | Role                    | Local Port |
| ------------------ | ----------------------- | ---------- |
| Prometheus         | Metrics collection      | 9090       |
| Grafana            | Visualization           | 3007       |
| Tempo              | Distributed tracing     | 3200       |
| OTel Collector     | Telemetry pipeline      | 4317/4318  |

### OpenTelemetry

All services are instrumented with the OpenTelemetry SDK for automatic trace propagation. The OTel Collector:

- Receives traces (OTLP gRPC + HTTP) and metrics from all services
- Filters noise (`/health`, `/metrics` paths)
- Exports traces to Tempo and metrics to Prometheus
- Applies memory limiting and batching

### Tempo

- 72-hour trace retention
- Service graph and span metrics generation
- Remote write to Prometheus with exemplars for trace-to-metric correlation

---

## Image Naming and Tagging

### Registry namespace

```
<aws-account-id>.dkr.ecr.<region>.amazonaws.com/<service>:<tag>
```

### Tags applied per publish

| Tag                  | Example           | Mutable? | Purpose                       |
| -------------------- | ----------------- | -------- | ----------------------------- |
| `sha-<full-git-sha>` | `sha-a1b2c3d4...` | No       | Primary deployment identifier |

**`latest` is never applied.** Using `latest` as a deployment identifier makes rollback and audit impossible.

### Tag vs. digest

| Concept | Example                      | Mutable?                       |
| ------- | ---------------------------- | ------------------------------ |
| Tag     | `auth:sha-abc123`            | Yes — a name can be reassigned |
| Digest  | `auth@sha256:def456...`      | No — content-addressed         |

Digests for each run are recorded in the workflow summary and as downloadable artifacts.

---

## Supply Chain Security

### Attestations

Every published image receives two cosign-signed attestations (keyless via Sigstore):

1. **SLSA build provenance** — records who built what, from which source, on which runner
2. **CycloneDX SBOM** — full software bill of materials attached as an OCI referrer

### Verification

```bash
# Verify SLSA provenance
cosign verify-attestation \
  --type slsaprovenance \
  --certificate-identity-regexp "github.com/gitcliff/microservices-devops-stack" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  <image>@<digest>

# Verify SBOM attestation
cosign verify-attestation \
  --type cyclonedx \
  --certificate-identity-regexp "github.com/gitcliff/microservices-devops-stack" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  <image>@<digest>
```

### DAST scanning

After a successful build-publish, the DAST workflow (`dast-scan.yml`):

1. Spins up the full Docker Compose stack (database + all services)
2. Runs OWASP ZAP baseline scans against the API gateway (port 3001) and frontend (port 3000)
3. Optionally runs active (full) scans with attack vectors
4. Uploads HTML reports as artifacts

---

## Vulnerability Policy

| Severity         | Fixed            | Action                     |
| ---------------- | ---------------- | -------------------------- |
| CRITICAL         | Available        | Block merge and publish    |
| HIGH             | Available        | Block merge and publish    |
| CRITICAL / HIGH  | No fix available | Allowed (--ignore-unfixed) |
| MEDIUM and below | Any              | Allowed                    |

The policy is enforced **identically** in both workflows via `.trivy.yaml`, the single source of truth. Both the PR image scan and the publish vulnerability gate reference this file.

**Daily rescan:** `trivy-rescan.yml` rescans all deployed images at 06:00 UTC against the latest Trivy DB, catching newly disclosed CVEs in already-deployed images.

### Exceptions

Documented exceptions are in `.trivyignore` at the repo root. Each entry must include:

- CVE ID
- Affected package and scope
- Rationale
- Owner and review date

---

## SBOM

**Format:** CycloneDX JSON (`*.cdx.json`)

**Contents:** OS packages and application dependencies discovered in the final production image by Trivy.

**Storage:** Uploaded as a GitHub Actions artifact (30-day retention) AND signed and pushed to ECR as an OCI referrer attestation on the published image.

**When generated:** Before the vulnerability gate — retained even if the gate blocks publication.

---

## Database

PostgreSQL 15 with four logical databases:

| Database     | Service         |
| ------------ | --------------- |
| `auth_db`    | auth            |
| `products_db`| product-service |
| `orders_db`  | orders          |
| `users_db`   | user-service    |

Setup scripts are in `database/`:

- `boutique_full.sql` — full schema and seed data
- `quick-seed.sql` — minimal test data
- `setup.sh` — automated initialization
- `init/` — Docker entrypoint scripts

---

## Running Locally with Docker Compose

```bash
# Copy env template and set POSTGRES_PASSWORD
cp .env.example .env

# Build and start all services (app + postgres + observability)
docker compose up --build -d

# Check service health
curl http://localhost:3002/health   # auth
curl http://localhost:3003/health   # product-service

# Access observability
# Grafana:    http://localhost:3007
# Prometheus: http://localhost:9090

# Tear down
docker compose down -v
```

---

## Configuring Credentials

### AWS (ECR publish + Infrastructure)

The publish workflow authenticates via OIDC — no long-lived AWS keys. Configure:

| Secret         | Value                                                |
| -------------- | ---------------------------------------------------- |
| `AWS_ROLE_ARN` | IAM role ARN from Terraform `ecr` module output      |

The role is created by the `ecr` Terraform module with trust policy scoped to the GitHub repo and branch.

### SonarQube / Snyk (optional)

| Secret            | Purpose                |
| ----------------- | ---------------------- |
| `SONAR_TOKEN`     | SonarQube quality gate |
| `SONAR_HOST_URL`  | SonarQube server URL   |
| `SNYK_TOKEN`      | Snyk dependency scan   |

---

## What Is Implemented vs. Future Enhancements

### Implemented

- [x] Multi-service Docker builds with correct contexts and `.dockerignore`
- [x] Commit SHA image tags (`sha-<full-sha>`) — traceable to source
- [x] Amazon ECR with KMS encryption and immutable tags
- [x] OIDC authentication for AWS (no stored credentials)
- [x] Trivy vulnerability gate (HIGH/CRITICAL, `--ignore-unfixed`)
- [x] CycloneDX SBOM generation and ECR attestation
- [x] SLSA build provenance attestation via cosign keyless signing
- [x] Kyverno admission policies for attestation verification
- [x] Artifact integrity: scan and publish operate on the same tar archive
- [x] Image digest capture and workflow summary
- [x] GitOps: automated manifest updates trigger ArgoCD sync
- [x] Infrastructure as Code: 8 Terraform modules (VPC, EKS, ECR, ArgoCD, Monitoring, Kyverno, External Secrets, Backup)
- [x] Infrastructure CI/CD with Checkov security scanning and drift detection
- [x] Full observability: Prometheus, Grafana, Tempo, OpenTelemetry Collector
- [x] DAST scanning with OWASP ZAP (API + frontend)
- [x] Daily Trivy rescan of deployed images
- [x] 9-gate PR validation (lint, test, SAST, secrets, dependencies, build, integration, DAST)
- [x] External Secrets Operator backed by AWS Secrets Manager
- [x] AWS Backup for EBS volume disaster recovery
- [x] Least-privilege GitHub token permissions
- [x] Concurrency control (no concurrent publishes to same ref)
- [x] Documented `.trivyignore` exceptions with rationale
- [x] Per-service RBAC: dedicated ServiceAccounts with `automountServiceAccountToken: false`
- [x] NetworkPolicies: least-privilege ingress/egress for all 10 workloads

### Future Enhancements

- [ ] **Semantic version tags** — Add `v*` tag support for formal releases triggered by git tags
- [ ] **Multi-platform builds** — Add `linux/arm64` via `docker buildx` with `--platform linux/amd64,linux/arm64`
- [ ] **Base image update automation** — Renovatebot or Dependabot configuration to open PRs when base images receive patches
- [ ] **Remote Terraform state** — Migrate from local backend to S3 + DynamoDB for team collaboration
- [ ] **Cost estimation** — Enable Infracost integration in infra-validation workflow
- [ ] **Runtime security** — OPA/Falco for runtime policy enforcement and anomaly detection

---

## Security Posture

This project implements a **security-conscious CI/CD pipeline and infrastructure** suitable as a portfolio demonstration of DevSecOps practices:

- **Build:** Secret scanning, SAST (Semgrep), dependency scanning (Snyk), container image scanning (Trivy)
- **Publish:** OIDC-based credential exchange, SBOM + provenance attestations (cosign), ECR tag immutability
- **Deploy:** Kyverno attestation verification, External Secrets for credential injection, ArgoCD GitOps
- **Runtime:** DAST scanning (OWASP ZAP), daily vulnerability rescan, drift detection
- **Infrastructure:** KMS encryption everywhere, VPC Flow Logs, least-privilege IAM, private EKS endpoint
