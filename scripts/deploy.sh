#!/bin/bash
# ═══════════════════════════════════════════════════════════════════════
# K8s 3-Tier Task Manager - Deployment Script
# ═══════════════════════════════════════════════════════════════════════
# This script deploys a complete 3-tier application to Kubernetes:
#   Tier 1: Frontend  (Nginx + HTML/CSS/JS)     → NodePort :30080
#   Tier 2: Backend   (Python Flask REST API)    → ClusterIP :5000
#   Tier 3: Database  (PostgreSQL 15)            → ClusterIP :5432
#
# Usage:
#   ./deploy.sh              Deploy the full 3-tier application
#   ./deploy.sh --cleanup    Remove all deployed resources
#   ./deploy.sh --status     Show current deployment status
#   ./deploy.sh --help       Show usage help
# ═══════════════════════════════════════════════════════════════════════

set -e

# ── Color Codes ──────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'
BOLD='\033[1m'

# ── Paths ────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
MANIFESTS="$PROJECT_DIR/manifests"

# ── Helper Functions ─────────────────────────────────────
print_banner() {
    echo ""
    echo -e "${CYAN}╔══════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║${NC}  ${BOLD}☸ Kubernetes 3-Tier Application Deployer${NC}            ${CYAN}║${NC}"
    echo -e "${CYAN}║${NC}  ${PURPLE}Frontend${NC} → ${BLUE}Backend API${NC} → ${GREEN}PostgreSQL${NC}              ${CYAN}║${NC}"
    echo -e "${CYAN}╚══════════════════════════════════════════════════════╝${NC}"
    echo ""
}

log_step() {
    echo -e "\n${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BOLD}  ▶ $1${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

log_info()    { echo -e "  ${GREEN}✓${NC} $1"; }
log_warning() { echo -e "  ${YELLOW}⚠${NC} $1"; }
log_error()   { echo -e "  ${RED}✗${NC} $1"; }
log_waiting() { echo -e "  ${CYAN}⏳${NC} $1"; }

# ── Cleanup ──────────────────────────────────────────────
cleanup() {
    log_step "Cleaning up - Removing all resources"
    echo -e "  Deleting namespace '${YELLOW}taskmanager${NC}' and all its resources..."
    kubectl delete namespace taskmanager --ignore-not-found=true 2>/dev/null
    log_info "Cleanup complete!"
    exit 0
}

# ── Status ───────────────────────────────────────────────
status() {
    log_step "Current Deployment Status"
    echo ""
    echo -e "  ${BOLD}Namespace:${NC}"
    kubectl get ns taskmanager 2>/dev/null | while IFS= read -r line; do echo "    $line"; done || echo -e "    ${RED}Not found${NC}"
    echo ""
    echo -e "  ${BOLD}Pods:${NC}"
    kubectl get pods -n taskmanager -o wide 2>/dev/null | while IFS= read -r line; do echo "    $line"; done || echo -e "    ${RED}No pods${NC}"
    echo ""
    echo -e "  ${BOLD}Services:${NC}"
    kubectl get svc -n taskmanager 2>/dev/null | while IFS= read -r line; do echo "    $line"; done || echo -e "    ${RED}No services${NC}"
    echo ""
    echo -e "  ${BOLD}PersistentVolumeClaims:${NC}"
    kubectl get pvc -n taskmanager 2>/dev/null | while IFS= read -r line; do echo "    $line"; done || echo -e "    ${RED}No PVCs${NC}"
    echo ""
    echo -e "  ${BOLD}Network Policies:${NC}"
    kubectl get networkpolicies -n taskmanager 2>/dev/null | while IFS= read -r line; do echo "    $line"; done || echo -e "    ${RED}No policies${NC}"
    echo ""

    NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)
    if [ -n "$NODE_IP" ]; then
        echo -e "  ${BOLD}API Health Check:${NC}"
        HEALTH=$(curl -s --max-time 5 "http://${NODE_IP}:30080/api/health" 2>/dev/null)
        if [ -n "$HEALTH" ]; then
            echo -e "    ${GREEN}$HEALTH${NC}"
        else
            echo -e "    ${RED}API not reachable${NC}"
        fi
    fi
    exit 0
}

# ── Handle arguments ─────────────────────────────────────
case "${1:-}" in
    --cleanup|-c)  print_banner; cleanup ;;
    --status|-s)   print_banner; status ;;
    --help|-h)
        print_banner
        echo "  Usage: $0 [OPTIONS]"
        echo ""
        echo "  Options:"
        echo "    (none)        Deploy the full 3-tier application"
        echo "    --cleanup,-c  Remove all deployed resources"
        echo "    --status,-s   Show current deployment status"
        echo "    --help,-h     Show this help message"
        echo ""
        exit 0
        ;;
esac

# ═══════════════════════════════════════════════════════════
# DEPLOYMENT
# ═══════════════════════════════════════════════════════════
print_banner

# ── Pre-flight Checks ────────────────────────────────────
log_step "Step 0/6: Pre-flight Checks"

if ! command -v kubectl &> /dev/null; then
    log_error "kubectl not found! Please install kubectl first."
    exit 1
fi
log_info "kubectl found: $(kubectl version --client --short 2>/dev/null || kubectl version --client 2>/dev/null | head -1)"

if ! kubectl cluster-info &> /dev/null; then
    log_error "Cannot connect to Kubernetes cluster!"
    exit 1
fi
log_info "Cluster connection: OK"

NODE_COUNT=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)
log_info "Cluster nodes: $NODE_COUNT"
kubectl get nodes --no-headers 2>/dev/null | while IFS= read -r line; do echo "    $line"; done

if [ ! -d "$MANIFESTS" ]; then
    log_error "Manifests directory not found at: $MANIFESTS"
    exit 1
fi
log_info "Manifests found at: $MANIFESTS"

# ═══════════════════════════════════════════════════════════
# STEP 1: Namespace
# ═══════════════════════════════════════════════════════════
log_step "Step 1/6: Creating Namespace"

kubectl apply -f "$MANIFESTS/00-namespace/namespace.yaml"
log_info "Namespace 'taskmanager' created"

# ═══════════════════════════════════════════════════════════
# STEP 2: Database Tier (PostgreSQL)
# ═══════════════════════════════════════════════════════════
log_step "Step 2/6: Deploying Tier 3 — Database (PostgreSQL 15)"

kubectl apply -f "$MANIFESTS/01-database/postgres-secret.yaml"
log_info "Database secrets created (user/password/dbname)"

kubectl apply -f "$MANIFESTS/01-database/postgres-configmap.yaml"
log_info "Database init SQL script configured"

kubectl apply -f "$MANIFESTS/01-database/postgres-pvc.yaml"
log_info "Persistent storage claimed (1Gi ReadWriteOnce)"

kubectl apply -f "$MANIFESTS/01-database/postgres-deployment.yaml"
log_info "PostgreSQL Deployment + ClusterIP Service :5432 created"

log_waiting "Waiting for PostgreSQL to be ready (up to 120s)..."
if kubectl wait --for=condition=Ready pod -l app=taskmanager,tier=database \
    -n taskmanager --timeout=120s 2>/dev/null; then
    log_info "PostgreSQL is running and accepting connections!"
else
    log_warning "PostgreSQL not ready yet — continuing (may still be initializing)..."
fi

# ═══════════════════════════════════════════════════════════
# STEP 3: Backend Tier (Flask API)
# ═══════════════════════════════════════════════════════════
log_step "Step 3/6: Deploying Tier 2 — Backend API (Python Flask)"

kubectl apply -f "$MANIFESTS/02-backend/backend-configmap.yaml"
log_info "Backend code configured (app.py + requirements.txt)"

kubectl apply -f "$MANIFESTS/02-backend/backend-deployment.yaml"
log_info "Backend Deployment (2 replicas) + ClusterIP Service :5000 created"

log_waiting "Waiting for Backend pods (init container installs deps, up to 180s)..."
if kubectl wait --for=condition=Ready pod -l app=taskmanager,tier=backend \
    -n taskmanager --timeout=180s 2>/dev/null; then
    log_info "Backend API is running and healthy!"
else
    log_warning "Backend pods not fully ready — init containers may still be installing..."
fi

# ═══════════════════════════════════════════════════════════
# STEP 4: Frontend Tier (Nginx)
# ═══════════════════════════════════════════════════════════
log_step "Step 4/6: Deploying Tier 1 — Frontend (Nginx)"

kubectl apply -f "$MANIFESTS/03-frontend/nginx-configmap.yaml"
log_info "Nginx reverse proxy configuration applied"

kubectl apply -f "$MANIFESTS/03-frontend/frontend-html-configmap.yaml"
log_info "Frontend HTML/CSS/JS application configured"

kubectl apply -f "$MANIFESTS/03-frontend/frontend-deployment.yaml"
log_info "Frontend Deployment (2 replicas) + NodePort Service :30080 created"

log_waiting "Waiting for Frontend pods (up to 60s)..."
if kubectl wait --for=condition=Ready pod -l app=taskmanager,tier=frontend \
    -n taskmanager --timeout=60s 2>/dev/null; then
    log_info "Frontend (Nginx) is running and serving!"
else
    log_warning "Frontend pods not fully ready yet..."
fi

# ═══════════════════════════════════════════════════════════
# STEP 5: Network Policies
# ═══════════════════════════════════════════════════════════
log_step "Step 5/6: Applying Network Policies (Security)"

if kubectl apply -f "$MANIFESTS/04-network-policies/network-policies.yaml" 2>/dev/null; then
    log_info "Policy applied: Database ← Backend only (port 5432)"
    log_info "Policy applied: Backend ← Frontend only (port 5000)"
else
    log_warning "Network policies may not be enforced (requires CNI like Calico/Cilium)"
fi

# ═══════════════════════════════════════════════════════════
# STEP 6: Verification
# ═══════════════════════════════════════════════════════════
log_step "Step 6/6: Verification"

echo ""
echo -e "  ${BOLD}Pods:${NC}"
kubectl get pods -n taskmanager -o wide 2>/dev/null | while IFS= read -r line; do echo "    $line"; done

echo ""
echo -e "  ${BOLD}Services:${NC}"
kubectl get svc -n taskmanager 2>/dev/null | while IFS= read -r line; do echo "    $line"; done

echo ""
echo -e "  ${BOLD}PVC:${NC}"
kubectl get pvc -n taskmanager 2>/dev/null | while IFS= read -r line; do echo "    $line"; done

NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)
if [ -z "$NODE_IP" ]; then
    NODE_IP="<NODE_IP>"
fi

echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║${NC}  ${BOLD}✅ 3-Tier Deployment Complete!${NC}                           ${GREEN}║${NC}"
echo -e "${GREEN}╠══════════════════════════════════════════════════════════╣${NC}"
echo -e "${GREEN}║${NC}                                                          ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}  ${BOLD}🌐 Open in browser:${NC}                                     ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}     ${CYAN}http://${NODE_IP}:30080${NC}                              ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}                                                          ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}  ${BOLD}🔍 Test the API:${NC}                                        ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}     ${CYAN}curl http://${NODE_IP}:30080/api/health${NC}            ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}     ${CYAN}curl http://${NODE_IP}:30080/api/tasks${NC}             ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}     ${CYAN}curl http://${NODE_IP}:30080/api/stats${NC}             ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}                                                          ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}  ${BOLD}📊 Status:${NC}    ./deploy.sh --status                      ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}  ${BOLD}🧹 Cleanup:${NC}   ./deploy.sh --cleanup                     ${GREEN}║${NC}"
echo -e "${GREEN}║${NC}                                                          ${GREEN}║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""
