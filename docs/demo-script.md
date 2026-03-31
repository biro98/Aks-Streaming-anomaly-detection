# Demo Script

## Overview

This script walks through a live demo of the AKS Streaming Anomaly Detection platform, showcasing both manufacturing and finance domains with different anomaly profiles.

## Pre-Demo Checklist

- [ ] AKS cluster deployed (`terraform apply` completed)
- [ ] Docker images built and pushed to ACR
- [ ] Helm release deployed (`helm upgrade --install` completed)
- [ ] `kubectl` access to the cluster confirmed
- [ ] Dashboard accessible (port-forward or Ingress)

## Demo Flow

### 1. Show Current State (2 min)

```bash
kubectl -n aks-stream get pods
kubectl -n aks-stream get svc
```

Open the dashboard: `http://<INGRESS_IP>/`

Point out: events/sec counter, anomaly rate near 0%, zero alerts.

### 2. Manufacturing — Normal Operation (3 min)

```bash
# Show event generator logs
kubectl -n aks-stream logs -f -l app.kubernetes.io/name=event-generator --tail=5
```

Show that events flow through → scores are near 0 → no alerts.

### 3. Inject Anomalies — Burst Profile (5 min)

```bash
# Patch the event generator to use burst anomaly profile
kubectl -n aks-stream set env deployment/event-generator ANOMALY_PROFILE=burst
```

Watch the dashboard:
- Anomaly rate spikes
- Alert table populates
- Consumer lag may increase

```bash
# Check alerts
kubectl -n aks-stream logs -l app.kubernetes.io/name=alerting-service --tail=20
```

### 4. KEDA Autoscaling (3 min)

```bash
# Increase generator rate to cause lag
kubectl -n aks-stream set env deployment/event-generator EVENT_GENERATOR_RATE=100

# Watch KEDA scale up consumers
kubectl -n aks-stream get hpa
watch kubectl -n aks-stream get pods -l app.kubernetes.io/name=stream-consumer
```

### 5. Switch to Finance Domain (3 min)

```bash
helm upgrade aks-stream k8s/base \
  --namespace aks-stream \
  --reuse-values \
  --set global.domainMode=finance

# Show finance events in logs
kubectl -n aks-stream logs -f -l app.kubernetes.io/name=event-generator --tail=5
```

### 6. Reset (1 min)

```bash
kubectl -n aks-stream set env deployment/event-generator ANOMALY_PROFILE=normal EVENT_GENERATOR_RATE=10
```

## Key Talking Points

1. **Single toggle**: `network_mode` switches the entire stack between public and private.
2. **No secrets**: Workload Identity — zero connection strings in the cluster.
3. **Autoscaling**: KEDA scales consumers based on Event Hubs lag.
4. **Multi-domain**: Same platform handles manufacturing sensors and financial transactions.
5. **Production-ready**: Network policies, PDBs, health probes, structured logging, Prometheus metrics.
