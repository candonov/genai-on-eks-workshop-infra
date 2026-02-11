#!/bin/bash
#
# Test script for Ministral-8B deployment
# Run this after terraform apply to validate the setup
#

set -e

echo "=========================================="
echo "Ministral-8B Deployment Test Script"
echo "=========================================="
echo ""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

pass() { echo -e "${GREEN}[PASS]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }
info() { echo -e "${YELLOW}[INFO]${NC} $1"; }

# Check prerequisites
echo "Checking prerequisites..."
echo ""

if ! command -v kubectl &> /dev/null; then
    fail "kubectl not found. Please install kubectl."
    exit 1
fi
pass "kubectl is installed"

if ! command -v curl &> /dev/null; then
    fail "curl not found. Please install curl."
    exit 1
fi
pass "curl is installed"

# Check kubectl context
if ! kubectl cluster-info &> /dev/null; then
    fail "Cannot connect to Kubernetes cluster. Run: aws eks update-kubeconfig --name genai-workshop --region <your-region>"
    exit 1
fi
pass "Connected to Kubernetes cluster"

echo ""
echo "=========================================="
echo "Checking Ministral-8B Resources"
echo "=========================================="
echo ""

# Check namespace
if kubectl get namespace ministral &> /dev/null; then
    pass "Namespace 'ministral' exists"
else
    fail "Namespace 'ministral' not found"
    exit 1
fi

# Check HF token secret
if kubectl get secret hf-token -n ministral &> /dev/null; then
    pass "HF token secret exists"
else
    fail "HF token secret not found"
    info "Ensure TF_VAR_hf_token was set during terraform apply"
fi

# Check model download job
echo ""
info "Checking model download job status..."
JOB_STATUS=$(kubectl get job ministral-download -n ministral -o jsonpath='{.status.conditions[0].type}' 2>/dev/null || echo "NotFound")

if [ "$JOB_STATUS" == "Complete" ]; then
    pass "Model download job completed"
elif [ "$JOB_STATUS" == "NotFound" ]; then
    fail "Model download job not found"
else
    info "Model download job status: $JOB_STATUS"
    info "Check logs: kubectl logs -n ministral job/ministral-download -f"
fi

# Check PVC
if kubectl get pvc ministral-model-pvc -n ministral &> /dev/null; then
    PVC_STATUS=$(kubectl get pvc ministral-model-pvc -n ministral -o jsonpath='{.status.phase}')
    if [ "$PVC_STATUS" == "Bound" ]; then
        pass "PVC is bound"
    else
        info "PVC status: $PVC_STATUS"
    fi
else
    fail "PVC 'ministral-model-pvc' not found"
fi

# Check vLLM deployment
echo ""
info "Checking vLLM deployment..."
if kubectl get deployment ministral-8b -n ministral &> /dev/null; then
    READY=$(kubectl get deployment ministral-8b -n ministral -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
    DESIRED=$(kubectl get deployment ministral-8b -n ministral -o jsonpath='{.spec.replicas}')

    if [ "$READY" == "$DESIRED" ] && [ "$READY" != "0" ]; then
        pass "vLLM deployment ready ($READY/$DESIRED replicas)"
    else
        info "vLLM deployment: $READY/$DESIRED replicas ready"
        info "Pod may still be starting. Check: kubectl get pods -n ministral"
    fi
else
    fail "Deployment 'ministral-8b' not found"
fi

# Check service
if kubectl get svc ministral-8b -n ministral &> /dev/null; then
    pass "Service 'ministral-8b' exists"
else
    fail "Service 'ministral-8b' not found"
fi

echo ""
echo "=========================================="
echo "Testing API Endpoint"
echo "=========================================="
echo ""

# Check if port 8000 is already being used (port-forward might be running)
if curl -s --connect-timeout 2 http://localhost:8000/health &> /dev/null; then
    pass "Port 8000 is accessible"

    # Test /v1/models endpoint
    info "Testing /v1/models endpoint..."
    MODELS_RESPONSE=$(curl -s http://localhost:8000/v1/models 2>/dev/null)

    if echo "$MODELS_RESPONSE" | grep -q "ministral-8b"; then
        pass "Model 'ministral-8b' is available"
    else
        info "Response: $MODELS_RESPONSE"
    fi

    # Test chat completion
    info "Testing chat completion..."
    CHAT_RESPONSE=$(curl -s http://localhost:8000/v1/chat/completions \
        -H "Content-Type: application/json" \
        -d '{
            "model": "ministral-8b",
            "messages": [{"role": "user", "content": "Say hello in exactly 3 words."}],
            "max_tokens": 20
        }' 2>/dev/null)

    if echo "$CHAT_RESPONSE" | grep -q "choices"; then
        pass "Chat completion working"
        echo ""
        info "Sample response:"
        echo "$CHAT_RESPONSE" | python3 -c "import sys,json; r=json.load(sys.stdin); print(r['choices'][0]['message']['content'])" 2>/dev/null || echo "$CHAT_RESPONSE"
    else
        fail "Chat completion failed"
        echo "$CHAT_RESPONSE"
    fi
else
    info "Port 8000 not accessible locally"
    info "Start port-forwarding in another terminal:"
    echo ""
    echo "    kubectl port-forward -n ministral svc/ministral-8b 8000:8000"
    echo ""
    info "Then run this script again to test the API"
fi

echo ""
echo "=========================================="
echo "Summary"
echo "=========================================="
echo ""
echo "If all checks passed, you're ready to run the notebooks!"
echo ""
echo "Next steps:"
echo "  1. Keep port-forward running: kubectl port-forward -n ministral svc/ministral-8b 8000:8000"
echo "  2. Set environment variables:"
echo "     export ENDPOINT_URL=http://localhost:8000"
echo "     export MODEL_NAME=ministral-8b"
echo "  3. Open notebooks/prompt-engineering/00_setup.ipynb"
echo ""
