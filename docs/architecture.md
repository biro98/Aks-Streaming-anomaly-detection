# Architecture

---

## 1. Public Deployment Architecture

```mermaid
flowchart TB
    subgraph Internet
        USER[Operator / Browser]
        GH[GitHub Actions<br/>Self-Hosted Runner]
    end

    subgraph Azure["Azure — West Europe"]
        subgraph RG["rg-aks-stream-dev-weu-001"]
            subgraph VNet["VNet 10.0.0.0/16"]
                subgraph AKSSub["snet-aks 10.0.0.0/22"]
                    subgraph AKS["AKS Cluster (public API)"]
                        NGINX[Web App Routing<br/>Managed NGINX Ingress<br/>External LB]
                        EG[Event Generator]
                        SC[Stream Consumer<br/>KEDA-scaled]
                        API[Anomaly Inference API<br/>FastAPI :8000]
                        ALERT[Alerting Service<br/>HTTP :8082]
                        DASH[Dashboard<br/>React SPA :80]
                    end
                end
            end

            EH[(Event Hubs<br/>public access)]
            BLOB[(ADLS Gen2<br/>public access)]
            KV[(Key Vault<br/>public access)]
            ACR[(ACR<br/>public access)]
            LOG[(Log Analytics +<br/>App Insights)]
        end

        STATE[(State Storage<br/>sttfstateaksstreamweu001)]
    end

    USER -->|HTTPS| NGINX
    NGINX -->|/| DASH
    NGINX -->|/api| API
    GH -->|OIDC + az login| AKS
    GH -->|docker push| ACR
    GH -->|terraform apply| STATE

    EG -->|publish events| EH
    EH -->|consume| SC
    SC -->|POST /score| API
    SC -->|persist raw/scored/DLQ| BLOB
    SC -->|POST anomalies| ALERT
    API -.->|Workload Identity| KV
    SC -.->|Workload Identity| EH
    SC -.->|Workload Identity| BLOB
    AKS -.->|pull images| ACR
    AKS -.->|logs + metrics| LOG

    style AKS fill:#e1f5fe,stroke:#0277bd
    style Internet fill:#fff3e0,stroke:#e65100
    style Azure fill:#e8f5e9,stroke:#2e7d32
```

**Key characteristics — public mode:**
- AKS API server is publicly accessible (optionally restricted by `allowed_api_server_cidrs`)
- All PaaS services (Event Hubs, Storage, Key Vault, ACR) are publicly accessible
- AKS Web App Routing add-on provides a managed NGINX Ingress Controller with an external Azure Load Balancer
- NSG on the AKS subnet allows inbound HTTP (80) and HTTPS (443) from Internet
- GitHub-hosted runners are disabled for this enterprise repository; all CI/CD runs on a self-hosted runner VM
- Suitable for dev/demo environments

---

## 2. Private Deployment Architecture

```mermaid
flowchart TB
    subgraph Internet
        USER[Operator via VPN /<br/>Azure Bastion]
        GH_CLOUD[GitHub.com]
    end

    subgraph Azure["Azure — West Europe"]
        subgraph RunnerRG["rg-gh-runner-aks-streaming-anomaly-detection"]
            RUNNER[Self-Hosted Runner VM<br/>Ubuntu 24.04<br/>Docker + kubectl + Helm]
        end

        subgraph BastionRG["Bastion + Jumpbox (optional)"]
            BASTION[Azure Bastion<br/>Basic SKU]
            JUMPBOX[Windows 11 Jumpbox<br/>snet-jumpbox 10.0.6.0/24]
        end

        subgraph RG["rg-aks-stream-dev-weu-001"]
            subgraph VNet["VNet 10.0.0.0/16"]
                subgraph AKSSub["snet-aks 10.0.0.0/22"]
                    subgraph AKS["AKS Cluster (private API)"]
                        ILB_DASH[Internal LB<br/>dashboard-internal :80]
                        ILB_API[Internal LB<br/>api-internal :8000]
                        EG[Event Generator]
                        SC[Stream Consumer<br/>KEDA-scaled]
                        API[Anomaly Inference API<br/>FastAPI :8000]
                        ALERT[Alerting Service<br/>HTTP :8082]
                        DASH[Dashboard<br/>React SPA :8080]
                    end
                end
                subgraph PESub["snet-pe 10.0.4.0/24"]
                    PE_EH[PE: Event Hubs]
                    PE_KV[PE: Key Vault]
                    PE_BLOB[PE: Storage]
                end
            end

            EH[(Event Hubs<br/>private endpoint)]
            BLOB[(ADLS Gen2<br/>private endpoint)]
            KV[(Key Vault<br/>private endpoint)]
            ACR[(ACR Premium<br/>public access)]
            LOG[(Log Analytics +<br/>App Insights)]
            DNS[Private DNS Zones<br/>servicebus / blob / vaultcore]
        end

        STATE[(State Storage<br/>sttfstateaksstreamweu001)]
    end

    GH_CLOUD -->|webhook trigger| RUNNER
    RUNNER -->|OIDC + az aks command invoke| AKS
    RUNNER -->|docker push| ACR
    RUNNER -->|terraform apply| STATE
    BASTION -->|RDP| JUMPBOX
    JUMPBOX -->|http://10.0.0.63| ILB_DASH
    JUMPBOX -->|http://10.0.0.64:8000| ILB_API
    USER -->|Azure Bastion| BASTION

    ILB_DASH -->|port 80| DASH
    ILB_API -->|port 8000| API
    EG -->|publish events| EH
    EH -->|consume| SC
    SC -->|POST /score| API
    SC -->|persist raw/scored/DLQ| BLOB
    SC -->|POST anomalies| ALERT

    PE_EH -.->|private link| EH
    PE_KV -.->|private link| KV
    PE_BLOB -.->|private link| BLOB
    DNS -.->|resolve| PE_EH
    DNS -.->|resolve| PE_KV
    DNS -.->|resolve| PE_BLOB

    AKS -.->|"pull images (public)"| ACR
    AKS -.->|logs + metrics| LOG

    style AKS fill:#e1f5fe,stroke:#0277bd
    style PESub fill:#fce4ec,stroke:#c62828
    style Internet fill:#fff3e0,stroke:#e65100
    style Azure fill:#e8f5e9,stroke:#2e7d32
    style RunnerRG fill:#f3e5f5,stroke:#6a1b9a
    style BastionRG fill:#fff9c4,stroke:#f9a825
```

**Key characteristics — private mode:**
- AKS API server is private (accessible only from within the VNet)
- Event Hubs, Storage, and Key Vault use private endpoints in the `snet-pe` subnet (`modules/private_endpoints/`)
- ACR uses Premium SKU but remains publicly accessible (AKS pulls images over the public endpoint)
- **Ingress is disabled** — Helm-managed internal Azure Load Balancer services (`dashboard-internal:80`, `api-internal:8000`) expose services within the VNet
- AKS cluster identity has Network Contributor on the VNet (required for internal LB provisioning)
- CI/CD uses `az aks command invoke` since the runner cannot reach the private API server directly
- Private DNS zones auto-resolve `*.privatelink.servicebus.windows.net`, `*.privatelink.blob.core.windows.net`, `*.privatelink.vaultcore.azure.net`
- Operator access via Azure Bastion → jumpbox → internal LB IPs (`http://10.0.0.63`, `http://10.0.0.64:8000`)
- Bastion + jumpbox are provisioned separately via `scripts/create-bastion.ps1` (not Terraform-managed)
- Suitable for production / security-hardened environments

---

## 3. Python Services — Code Flow

```mermaid
flowchart TD
    subgraph EG["event-generator"]
        EG_CLI[Typer CLI: main.py] -->|--rate, --domain| EG_LOOP[Generate Loop]
        EG_LOOP -->|domain_mode?| EG_MFG{manufacturing}
        EG_LOOP -->|domain_mode?| EG_FIN{finance}
        EG_MFG -->|ManufacturingEvent| EG_PROF[Apply Anomaly Profile<br/>normal / burst / drift /<br/>noisy / incident-replay]
        EG_FIN -->|FinanceEvent| EG_PROF
        EG_PROF -->|serialize JSON| EG_SEND[EventHubProducerClient<br/>send_batch]
    end

    subgraph SC["stream-consumer"]
        SC_RECV[EventHubConsumerClient<br/>on_event callback] -->|raw JSON| SC_VALIDATE[Schema Validation<br/>Pydantic parse]
        SC_VALIDATE -->|valid| SC_FEAT[Feature Engineering<br/>compute_manufacturing_features<br/>compute_finance_features]
        SC_VALIDATE -->|invalid| SC_DLQ[Persist to dead-letter<br/>blob container]
        SC_FEAT -->|feature dict| SC_CALL[HTTP POST /score<br/>to Inference API<br/>tenacity retry 3×]
        SC_CALL -->|ScoredEvent| SC_PERSIST[Persist to ADLS Gen2<br/>raw-events / scored-events]
        SC_CALL -->|anomaly_label != normal| SC_ALERT[HTTP POST to<br/>Alerting Service :8082]
        SC_PERSIST --> SC_METRICS[Prometheus Metrics<br/>events_ingested_total<br/>events_scored_total<br/>processing_lag_seconds]
    end

    subgraph API["anomaly-inference-api"]
        API_START[FastAPI startup] -->|domain_mode| API_LOAD[load_model]
        API_LOAD -->|joblib exists?| API_ML[MLModel<br/>IsolationForest]
        API_LOAD -->|fallback| API_RULES[RulesModel<br/>threshold-based]
        API_SCORE[POST /score] -->|feature dict| API_MODEL[model.score]
        API_MODEL -->|anomaly_score,<br/>label, reasons| API_RESP[ScoredEvent response]
        API_MODEL -->|store in ring buffer| API_RING[In-Memory Ring Buffer<br/>deque maxlen=10k]
        API_STATUS[GET /status] -->|aggregated KPIs| API_RING
        API_TS[GET /scores/timeseries] -->|bucketed time-series| API_RING
        API_RECENT[GET /scores/recent] -->|raw scored events| API_RING
        API_HEALTH[GET /health] -->|200 OK| API_LIVE[Liveness]
        API_READY[GET /ready] -->|model loaded?| API_READINESS[Readiness]
        API_METRICS[GET /metrics] -->|prometheus| API_PROM[inference_latency_seconds<br/>events_scored_total]
    end

    subgraph ALERT["alerting-service"]
        ALERT_HTTP[HTTP POST :8082] -->|scored JSON| ALERT_CHECK{anomaly_label<br/>== normal?}
        ALERT_CHECK -->|yes| ALERT_SKIP[Skip]
        ALERT_CHECK -->|no| ALERT_DEDUP[Cooldown Check<br/>5 min per entity]
        ALERT_DEDUP -->|cooled down| ALERT_SUPPRESS[Suppress]
        ALERT_DEDUP -->|fire| ALERT_SINK[Alert Sinks]
        ALERT_SINK --> ALERT_LOG[Log Sink<br/>structlog warning]
        ALERT_SINK --> ALERT_WEBHOOK[Webhook Sink<br/>httpx POST]
        ALERT_SINK --> ALERT_PROM[Prometheus<br/>anomalies_detected_total]
    end

    subgraph SHARED["shared/python/common"]
        CFG[config.py<br/>Pydantic BaseSettings]
        LOG_LIB[logging.py<br/>structlog setup]
        TEL[telemetry.py<br/>Prometheus counters/histograms]
        SCH_MFG[schemas/manufacturing.py]
        SCH_FIN[schemas/finance.py]
        SCH_SC[schemas/scored.py]
        FE[feature_engineering/]
        MI[model_interfaces/<br/>AnomalyModel ABC]
    end

    EG_SEND -->|Event Hubs| SC_RECV
    SC_CALL -->|HTTP| API_SCORE
    SC_ALERT -->|HTTP| ALERT_HTTP
    EG_CLI -.->|imports| CFG
    SC_RECV -.->|imports| SCH_MFG
    SC_RECV -.->|imports| SCH_FIN
    SC_FEAT -.->|imports| FE
    API_LOAD -.->|imports| MI
    API_RESP -.->|imports| SCH_SC
    ALERT_HTTP -.->|imports| TEL

    style SHARED fill:#f3e5f5,stroke:#6a1b9a
    style EG fill:#e3f2fd,stroke:#1565c0
    style SC fill:#e8f5e9,stroke:#2e7d32
    style API fill:#fff3e0,stroke:#e65100
    style ALERT fill:#fce4ec,stroke:#c62828
```

### Service responsibilities

| Service | Entry Point | Protocol | Key Dependencies |
|---------|-------------|----------|------------------|
| **event-generator** | `main.py` (Typer CLI) | Event Hubs producer | `azure-eventhub`, `common.schemas` |
| **stream-consumer** | `main.py` | Event Hubs consumer → HTTP | `azure-eventhub`, `httpx`, `tenacity`, `common.feature_engineering` |
| **anomaly-inference-api** | `main.py` (FastAPI) | HTTP REST | `fastapi`, `joblib`, `scikit-learn`, `common.model_interfaces` |
| **dashboard** | `index.html` (React SPA) | HTTP static + `/api/*` via ingress | `react`, `recharts`, `vite` |
| **alerting-service** | `main.py` (HTTP server) | HTTP POST in | `httpx`, `common.telemetry` |

### Shared library dependency graph

```mermaid
graph TD
    CFG[common.config] --> PYDANTIC[pydantic-settings]
    LOG[common.logging] --> STRUCTLOG[structlog]
    TEL[common.telemetry] --> PROM[prometheus-client]
    SCH[common.schemas.*] --> PYDANTIC
    FE[common.feature_engineering] --> SCH
    MI[common.model_interfaces] --> JOBLIB[joblib / sklearn]
    MI --> SCH
```

---

## 4. Dashboard (React SPA) — UI Architecture

```mermaid
flowchart LR
    subgraph Browser
        APP[App.tsx<br/>Root Component]
        APP --> HEADER[Header Bar<br/>Status Pills + Live Indicator]
        APP --> KPI[KPI Cards Row]
        APP --> CHARTS[Charts Grid]
        APP --> TABLE[Alert Table]

        KPI --> C1["Events / sec"]
        KPI --> C2["Anomaly Rate %"]
        KPI --> C3["Total Anomalies"]
        KPI --> C4["Active Alerts"]

        CHARTS --> CH1[Event Throughput<br/>AreaChart]
        CHARTS --> CH2[Anomaly Rate<br/>AreaChart]
        CHARTS --> CH3[Score Timeline<br/>ScatterChart]
        CHARTS --> CH4[Score Distribution<br/>Histogram BarChart]
        CHARTS --> CH5[Top Features<br/>Horizontal BarChart]
        CHARTS --> CH6[Anomaly Count<br/>BarChart]
        CHARTS --> CH7[Score Trends<br/>LineChart avg+max]
    end

    subgraph K8S["Kubernetes (aks-stream namespace)"]
        ING[Web App Routing<br/>Managed NGINX Ingress]
        DASH_POD[Dashboard Pod<br/>nginx :8080]
        API_SVC[anomaly-inference-api<br/>Service :8000]
    end

    Browser -->|GET /| ING
    ING -->|"/(.*)"|DASH_POD
    DASH_POD -->|serve React bundle| Browser
    Browser -->|fetch /api/*| ING
    ING -->|"rewrite /api/(.*) → /$1"| API_SVC
    API_SVC -->|GET /status<br/>GET /scores/timeseries<br/>GET /scores/recent| Browser

    style Browser fill:#e3f2fd,stroke:#1565c0
    style K8S fill:#e8f5e9,stroke:#2e7d32
```

### UI build pipeline

```mermaid
flowchart LR
    SRC["src/<br/>main.tsx + App.tsx"] -->|npm run build| VITE[Vite 6<br/>TypeScript → JS]
    VITE -->|dist/| STATIC[Static Bundle<br/>index.html + assets/]
    STATIC -->|COPY into| NGINX[Docker: nginx:alpine<br/>Multi-stage build]
    NGINX -->|port 80| READY[Ready to deploy]

    style SRC fill:#fff3e0,stroke:#e65100
    style NGINX fill:#e1f5fe,stroke:#0277bd
```

### Request flow

1. Browser loads `index.html` via the managed NGINX ingress (`/` → dashboard pod)
2. React SPA mounts and polls three API endpoints every 3 seconds:
   - `GET /api/status` → aggregated KPIs (events/sec, anomaly rate, total anomalies, recent alerts)
   - `GET /api/scores/timeseries?minutes=5&bucket_seconds=10` → bucketed time-series for charts
   - `GET /api/scores/recent?minutes=5` → raw scored events for scatter plot and feature analysis
3. Ingress rewrites `/api/(.*)` → `/$1` and forwards to the `anomaly-inference-api` Service
4. The inference API serves metrics from an in-memory ring buffer (last 10k scored events)
5. Recharts renders 7 interactive charts: throughput, anomaly rate, score timeline, score distribution, top features, anomaly count, and score trend lines
6. Alert table shows recent anomalies with severity badges and reason codes

---

## 5. Network Modes Comparison

| Feature                  | `public`                        | `private`                              |
| ------------------------ | ------------------------------- | -------------------------------------- |
| AKS API server           | Public endpoint                 | Private endpoint                       |
| ACR                      | Standard SKU, public access     | Premium SKU, public access             |
| Key Vault                | Public access                   | Private endpoint                       |
| Event Hubs               | Public access                   | Private endpoint                       |
| Storage (ADLS Gen2)      | Public access                   | Private endpoint                       |
| Service exposure          | Web App Routing ingress (external LB) | Internal Azure LB services (no ingress) |
| Dashboard access          | `http://<INGRESS-IP>/`          | `http://10.0.0.63` via Bastion/jumpbox |
| API access                | `http://<INGRESS-IP>/api/*`     | `http://10.0.0.64:8000` via Bastion    |
| CI/CD deploy method       | `helm upgrade` (direct)         | `az aks command invoke` (tunneled)     |
| GitHub runner             | Self-hosted (enterprise req.)   | Self-hosted (enterprise req.)          |
| Network policies          | Allow from app-routing-system   | Allow from any source (VNet-isolated)  |
| Private DNS zones         | N/A                             | servicebus, blob, vaultcore            |
| Bastion / jumpbox         | Not needed                      | Optional (for UI access)               |

The `network_mode` variable in Terraform drives all infrastructure toggles. The Helm chart's `values-private.yaml` / `values-public.yaml` overlays drive the K8s-level differences (ingress vs internal LB, network policy rules).

## 6. Domain Modes

- **manufacturing**: Sensor telemetry — temperature, pressure, vibration, flow rate, power, throughput.
- **finance**: Transaction fraud detection — amount, velocity, distance, card-present flag.

## 7. Authentication

All service-to-Azure communication uses **Workload Identity** (federated OIDC credentials on managed identities). No secrets are stored or mounted in pods.

## 8. Autoscaling

The platform uses two complementary autoscaling mechanisms:

| Mechanism | Target | Trigger | Range |
|-----------|--------|---------|-------|
| **KEDA ScaledObject** | stream-consumer | Event Hubs consumer group lag | 1 – 10 pods |
| **HPA** (CPU/memory) | anomaly-inference-api | CPU ≥ 70 % or memory ≥ 80 % | 2 – 8 pods (manufacturing) / 3 – 12 pods (finance) |
| **HPA** (CPU/memory) | alerting-service | CPU ≥ 70 % or memory ≥ 80 % | 1 – 4 pods (manufacturing) / 2 – 6 pods (finance) |
| **HPA** (CPU, optional) | dashboard | CPU ≥ 80 % | 1 – 3 pods (disabled by default) |

**How they work together:** When event throughput spikes, KEDA scales the stream-consumer
based on Event Hub lag. More consumer pods generate more inference requests, which raises
CPU/memory on the anomaly-inference-api — triggering its HPA to scale out. If anomaly rates
are high, the alerting-service HPA follows the same pattern.

Scale-up is aggressive (up to 2 pods per minute) while scale-down is conservative
(stabilization window of 5 minutes, 1 pod removed per 2 minutes) to avoid flapping.

All HPAs use `autoscaling/v2` and work identically in public and private network modes
(Metrics Server is built into AKS).

---

## 9. Model Retraining

Models can be retrained via three mechanisms:

| Method | Trigger | Network Mode | How |
|--------|---------|-------------|-----|
| **Manual** | Developer runs `scripts/train_models.py` | Both | Local CLI with `--upload` flag to push to Blob Storage |
| **GitHub Actions** | `retrain.yml` (manual dispatch or weekly schedule) | Both | Trains on runner, uploads to Blob, restarts inference API pod. Private mode uses `az aks command invoke` for the restart. |
| **K8s CronJob** | Helm-managed schedule (default: weekly Sunday 02:00 UTC) | Both | Runs inside the cluster using the `model-retrain` Docker image with Workload Identity for Blob access |

Each training run produces a version tag (`v<YYYYMMDDTHHMMSS>-<git-sha>`) and uploads artefacts
to `models/<domain>/<version>/` and `models/<domain>/latest/` in Azure Blob Storage.

The CronJob is disabled by default. Enable it in Helm values:
```yaml
modelRetrain:
  enabled: true
  schedule: "0 2 * * 0"
  storageAccount: "<your-storage-account>"
```
