# Prompt Engineering Tutorial with Ministral-8B on EKS

This directory contains Jupyter notebooks for learning prompt engineering techniques using Mistral's Ministral-8B model running on Amazon EKS with vLLM.

## Prerequisites

Before running these notebooks, ensure the Terraform infrastructure is deployed:

```bash
cd ../terraform
terraform init
terraform apply
```

## Notebooks Overview

| Notebook | Topic | Key Concepts |
|----------|-------|--------------|
| `00_setup.ipynb` | Setup & Configuration | OpenAI SDK, endpoint config, helper functions |
| `01_basic_prompt_structure.ipynb` | Prompt Anatomy | System vs user prompts, message format |
| `02_role_and_purpose.ipynb` | Role Definition | Expert patterns, persona creation |
| `03_clear_structured_instructions.ipynb` | Organization | Markdown/XML structure, avoiding pitfalls |
| `04_formatting_and_delimiters.ipynb` | Data Separation | Delimiters, prompt injection prevention |
| `05_few_shot_prompting.ipynb` | Learning by Example | Zero/one/few-shot techniques |
| `06_controlling_output_format.ipynb` | Output Control | JSON, markdown, structured responses |
| `07_step_by_step_reasoning.ipynb` | Chain of Thought | Step-by-step reasoning, tag parsing |
| `08_reducing_hallucinations.ipynb` | Grounding | Citation, confidence, context-based answers |
| `09_putting_it_all_together.ipynb` | Real Applications | Customer support, document Q&A systems |

## Quick Start

### 1. Set your Hugging Face Token

Ministral-8B is a gated model. You need a HF token with access granted.

```bash
# Get your token from: https://huggingface.co/settings/tokens
# Request access at: https://huggingface.co/mistralai/Ministral-8B-Instruct-2410

export TF_VAR_hf_token='your-huggingface-token'
```

### 2. Deploy Infrastructure

```bash
cd /path/to/genai-on-eks-workshop-infra/terraform

# Initialize and apply
terraform init
terraform apply
```

### 3. Configure kubectl

```bash
# Get the command from terraform output
aws eks update-kubeconfig --region <your-region> --name genai-workshop
```

### 4. Wait for Model Download

The model download job runs automatically. Monitor its progress:

```bash
# Watch the download job
kubectl get jobs -n ministral -w

# Check job logs
kubectl logs -n ministral job/ministral-download -f
```

This downloads ~16GB and uploads to S3. It runs once during initial deployment.

### 5. Wait for vLLM Pod

```bash
# Watch the vLLM pod start
kubectl get pods -n ministral -w

# The pod will be Ready once the model is loaded (~3-5 min after download completes)
```

### 6. Port-Forward to Access vLLM

```bash
kubectl port-forward -n ministral svc/ministral-8b 8000:8000
```

Keep this running in a separate terminal.

### 7. Test the Connection

```bash
# Check available models
curl http://localhost:8000/v1/models

# Test a simple completion
curl http://localhost:8000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "ministral-8b",
    "messages": [{"role": "user", "content": "Hello!"}]
  }'
```

### 8. Run the Notebooks

```bash
# Set environment variables
export ENDPOINT_URL=http://localhost:8000
export MODEL_NAME=ministral-8b

# Start Jupyter
jupyter lab
```

Open `00_setup.ipynb` and work through the notebooks in order.

## Troubleshooting

### Model download job failed

```bash
# Check job status
kubectl describe job ministral-download -n ministral

# Check logs
kubectl logs -n ministral job/ministral-download

# Common issues:
# - HF token not set or invalid
# - Model access not granted on HuggingFace
# - Insufficient memory (needs 8GB)
```

### vLLM pod not starting

```bash
# Check pod status
kubectl describe pod -n ministral -l app=ministral-8b

# Check logs
kubectl logs -n ministral -l app=ministral-8b

# Common issues:
# - GPU node not provisioned (wait for Karpenter)
# - Model not downloaded to S3 yet
# - PVC not bound
```

### GPU node not provisioning

```bash
# Check Karpenter logs
kubectl logs -n kube-system -l app.kubernetes.io/name=karpenter

# Check NodePool
kubectl get nodepool gpu -o yaml

# Verify GPU quota in your AWS account
```

### Connection refused on port 8000

```bash
# Ensure port-forward is running
kubectl port-forward -n ministral svc/ministral-8b 8000:8000

# Check if service exists
kubectl get svc -n ministral
```

## Cost Considerations

Running this infrastructure incurs AWS costs:

| Resource | Approximate Cost |
|----------|-----------------|
| EKS Cluster | $0.10/hour |
| GPU Node (g6e.2xlarge) | ~$1.50/hour |
| NAT Gateway | $0.045/hour |
| S3 Storage | ~$0.50/month for model |

**Remember to destroy resources when done:**

```bash
terraform destroy
```

## Architecture

```
                    ┌─────────────────────────────────────┐
                    │           EKS Cluster               │
                    │                                     │
  ┌─────────────┐   │  ┌─────────────────────────────┐   │
  │   Jupyter   │───┼──│     ministral namespace      │   │
  │  Notebooks  │   │  │  ┌───────────────────────┐  │   │
  │  (local)    │   │  │  │   vLLM Deployment     │  │   │
  └─────────────┘   │  │  │   (ministral-8b)      │  │   │
        │           │  │  │   GPU: 1x NVIDIA      │  │   │
        │           │  │  └───────────┬───────────┘  │   │
        │           │  │              │              │   │
   port-forward     │  │  ┌───────────▼───────────┐  │   │
   :8000            │  │  │   Service             │  │   │
        │           │  │  │   (ClusterIP:8000)    │  │   │
        │           │  │  └───────────────────────┘  │   │
        │           │  │              │              │   │
        │           │  │  ┌───────────▼───────────┐  │   │
        │           │  │  │   PVC (S3 CSI)        │  │   │
        │           │  │  │   /models mount       │  │   │
        │           │  │  └───────────┬───────────┘  │   │
        │           │  └──────────────┼──────────────┘   │
        │           │                 │                  │
        │           └─────────────────┼──────────────────┘
        │                             │
        │                    ┌────────▼────────┐
        │                    │   S3 Bucket     │
        │                    │ ministral-8b/   │
        │                    │ (model files)   │
        │                    └─────────────────┘
        │
   OpenAI-compatible API
   /v1/chat/completions
```

## What You'll Learn

By completing these notebooks, you'll master:

1. **Prompt Structure** - How system and user prompts work together
2. **Role Definition** - Creating effective AI personas
3. **Structured Instructions** - Organizing complex prompts
4. **Delimiters** - Safely separating instructions from data
5. **Few-Shot Learning** - Teaching by example
6. **Output Control** - Getting structured, parseable responses
7. **Reasoning** - Improving accuracy with step-by-step thinking
8. **Hallucination Reduction** - Grounding responses in provided context
9. **Real-World Integration** - Building production-ready AI assistants
