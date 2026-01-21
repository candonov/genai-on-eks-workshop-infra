################################################################################
# Ministral-8B Integration for Prompt Engineering Workshop
#
# This file adds:
# 1. Secure HF token handling (via variable or AWS Secrets Manager)
# 2. Kubernetes secret for HF token
# 3. Model download job for Ministral-8B
# 4. vLLM deployment for model serving
# 5. Namespace and service resources
################################################################################

################################################################################
# Namespace for Ministral workloads
################################################################################

resource "kubectl_manifest" "ministral_namespace" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons
  ]

  yaml_body = <<-YAML
    apiVersion: v1
    kind: Namespace
    metadata:
      name: ministral
      labels:
        app.kubernetes.io/name: ministral
        app.kubernetes.io/component: prompt-engineering
  YAML
}

################################################################################
# HF Token - Kubernetes Secret
# The token value comes from var.hf_token (set via TF_VAR_hf_token env var)
################################################################################

resource "kubectl_manifest" "hf_token_secret" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    kubectl_manifest.ministral_namespace
  ]

  sensitive_fields = ["data.token"]

  yaml_body = <<-YAML
    apiVersion: v1
    kind: Secret
    metadata:
      name: hf-token
      namespace: ministral
    type: Opaque
    data:
      token: ${base64encode(var.hf_token)}
  YAML
}

################################################################################
# Download Ministral-8B from HuggingFace and upload to S3
# This requires HF token since Ministral-8B is a gated model
################################################################################

resource "kubectl_manifest" "job_ministral_download" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    kubectl_manifest.model_storage_service_account,
    aws_eks_pod_identity_association.model_storage,
    aws_s3_bucket.model_storage,
    kubectl_manifest.hf_token_secret,
    kubectl_manifest.ministral_namespace
  ]

  server_side_apply = true
  yaml_body         = <<-YAML
    apiVersion: batch/v1
    kind: Job
    metadata:
      name: ministral-download
      namespace: ministral
    spec:
      backoffLimit: 3
      activeDeadlineSeconds: 7200
      template:
        spec:
          serviceAccountName: model-storage-sa
          restartPolicy: Never
          containers:
          - name: downloader
            image: python:3.11-slim
            command: ["/bin/bash", "-c"]
            args:
            - |
              set -e
              pip install -q huggingface_hub boto3

              echo "Logging in to Hugging Face..."
              python3 -c "from huggingface_hub import login; import os; login(token=os.environ['HF_TOKEN'])"

              echo "Downloading Ministral-8B-Instruct-2410 from HuggingFace..."
              python3 -c "from huggingface_hub import snapshot_download; snapshot_download('mistralai/Ministral-8B-Instruct-2410', local_dir='/tmp/ministral-8b')"

              echo "Uploading to S3 bucket: ${aws_s3_bucket.model_storage.bucket}"
              python3 << 'EOF'
              import boto3
              import os
              from pathlib import Path

              s3 = boto3.client('s3')
              bucket = "${aws_s3_bucket.model_storage.bucket}"
              local_dir = Path("/tmp/ministral-8b")

              for file_path in local_dir.rglob("*"):
                  if file_path.is_file():
                      s3_key = f"ministral-8b/{file_path.relative_to(local_dir)}"
                      print(f"Uploading {file_path.name}...")
                      s3.upload_file(str(file_path), bucket, s3_key)

              print("Upload complete!")
              EOF
            env:
            - name: HF_TOKEN
              valueFrom:
                secretKeyRef:
                  name: hf-token
                  key: token
            resources:
              requests:
                memory: "4Gi"
                cpu: "2"
              limits:
                memory: "8Gi"
                cpu: "4"
  YAML
}

################################################################################
# S3 Storage for Ministral-8B (PV and PVC)
################################################################################

resource "aws_s3_object" "ministral_prefix" {
  bucket = aws_s3_bucket.model_storage.bucket
  key    = "ministral-8b/"
  source = "/dev/null"

  tags = merge(local.tags, {
    Name        = "ministral-8b-prefix"
    Purpose     = "Ministral-8B model storage"
    Environment = "workshop"
  })
}

resource "kubectl_manifest" "ministral_model_pv" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    aws_s3_bucket.model_storage,
    aws_s3_object.ministral_prefix
  ]

  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "PersistentVolume"
    metadata = {
      name = "ministral-model-pv"
      labels = {
        "app.kubernetes.io/name"      = "ministral-model-storage"
        "app.kubernetes.io/component" = "storage"
      }
    }
    spec = {
      capacity = {
        storage = "50Gi"
      }
      accessModes                   = ["ReadOnlyMany"]
      persistentVolumeReclaimPolicy = "Retain"
      csi = {
        driver       = "s3.csi.aws.com"
        volumeHandle = "s3-csi-ministral-volume"
        volumeAttributes = {
          bucketName = aws_s3_bucket.model_storage.bucket
          prefix     = "ministral-8b/"
          region     = local.region
        }
      }
    }
  })
}

resource "kubectl_manifest" "ministral_model_pvc" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    kubectl_manifest.ministral_model_pv,
    kubectl_manifest.ministral_namespace
  ]

  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "PersistentVolumeClaim"
    metadata = {
      name      = "ministral-model-pvc"
      namespace = "ministral"
      labels = {
        "app.kubernetes.io/name"      = "ministral-model-storage"
        "app.kubernetes.io/component" = "storage"
      }
    }
    spec = {
      accessModes = ["ReadOnlyMany"]
      volumeName  = "ministral-model-pv"
      resources = {
        requests = {
          storage = "50Gi"
        }
      }
    }
  })
}

################################################################################
# vLLM Deployment for Ministral-8B
################################################################################

resource "kubectl_manifest" "ministral_vllm_deployment" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    kubectl_manifest.ministral_namespace,
    kubectl_manifest.ministral_model_pvc,
    kubectl_manifest.hf_token_secret,
    kubectl_manifest.karpenter_node_pool_gpu
  ]

  server_side_apply = true
  yaml_body         = <<-YAML
    apiVersion: apps/v1
    kind: Deployment
    metadata:
      name: ministral-8b
      namespace: ministral
      labels:
        app: ministral-8b
        app.kubernetes.io/name: ministral-8b
        app.kubernetes.io/component: inference
    spec:
      replicas: 1
      selector:
        matchLabels:
          app: ministral-8b
      template:
        metadata:
          labels:
            app: ministral-8b
        spec:
          containers:
            - name: vllm
              image: vllm/vllm-openai:v0.7.3
              command: ["/bin/sh", "-c"]
              args:
                - |
                  vllm serve /models \
                    --served-model-name ministral-8b \
                    --host 0.0.0.0 \
                    --port 8000 \
                    --max-model-len 8192 \
                    --tokenizer-mode mistral
              env:
                - name: HUGGING_FACE_HUB_TOKEN
                  valueFrom:
                    secretKeyRef:
                      name: hf-token
                      key: token
                - name: VLLM_LOGGING_LEVEL
                  value: "INFO"
              ports:
                - containerPort: 8000
                  protocol: TCP
              resources:
                limits:
                  nvidia.com/gpu: 1
                requests:
                  cpu: "4"
                  memory: "16Gi"
                  nvidia.com/gpu: 1
              livenessProbe:
                httpGet:
                  path: /health
                  port: 8000
                initialDelaySeconds: 300
                periodSeconds: 30
                timeoutSeconds: 10
                failureThreshold: 5
              readinessProbe:
                httpGet:
                  path: /health
                  port: 8000
                initialDelaySeconds: 300
                periodSeconds: 10
                timeoutSeconds: 5
                failureThreshold: 5
              volumeMounts:
                - name: model-storage
                  mountPath: /models
                  readOnly: true
          volumes:
            - name: model-storage
              persistentVolumeClaim:
                claimName: ministral-model-pvc
          tolerations:
            - key: "nvidia.com/gpu"
              operator: "Exists"
              effect: "NoSchedule"
  YAML
}

################################################################################
# Service for vLLM
################################################################################

resource "kubectl_manifest" "ministral_service" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    kubectl_manifest.ministral_namespace,
    kubectl_manifest.ministral_vllm_deployment
  ]

  yaml_body = <<-YAML
    apiVersion: v1
    kind: Service
    metadata:
      name: ministral-8b
      namespace: ministral
      labels:
        app: ministral-8b
        app.kubernetes.io/name: ministral-8b
        app.kubernetes.io/component: inference
    spec:
      type: ClusterIP
      ports:
        - name: http
          port: 8000
          targetPort: 8000
          protocol: TCP
      selector:
        app: ministral-8b
  YAML
}

################################################################################
# ServiceMonitor for Prometheus metrics (vLLM exposes /metrics)
################################################################################

resource "kubectl_manifest" "ministral_service_monitor" {
  depends_on = [
    module.eks,
    module.eks.cluster_addons,
    kubectl_manifest.ministral_namespace,
    kubectl_manifest.ministral_service,
    helm_release.kube_prometheus_stack
  ]

  yaml_body = <<-YAML
    apiVersion: monitoring.coreos.com/v1
    kind: ServiceMonitor
    metadata:
      name: ministral-8b
      namespace: ministral
      labels:
        app: ministral-8b
    spec:
      selector:
        matchLabels:
          app: ministral-8b
      endpoints:
        - port: http
          path: /metrics
          interval: 30s
  YAML
}
