# GenAI on EKS Workshop Infrastructure

This Terraform configuration is a replica of the infrastructure used for the [GenAI on EKS Workshop](https://catalog.workshops.aws/genai-on-eks/). It provides an environment for running generative AI workloads on Amazon EKS.

## Overview

This Terraform setup creates a comprehensive infrastructure for deploying and managing generative AI models on Amazon EKS, including:

- **EKS Auto Mode Cluster** - A Kubernetes 1.34 cluster with Auto Mode enabled for simplified node management
- **Additional Karpenter Resources** - Custom NodeClass and NodePool for GPU workloads with optimized configurations
- **S3 Model Storage** - Dedicated S3 bucket with CSI driver integration for efficient model storage and access
- **Observability Stack** - Monitoring solution with Prometheus, Grafana, and custom dashboards for vLLM, Ray, and DCGM metrics

## Prerequisites

Before deploying this infrastructure, ensure you have:

1. **AWS CLI** - Installed and configured with appropriate credentials

   ```bash
   aws --version
   ```

2. **Terraform** - Version 1.0 or later

   ```bash
   terraform --version
   ```

3. **kubectl** - Kubernetes command-line tool

   ```bash
   kubectl version --client
   ```

4. **AWS Account Permissions** - Your AWS credentials must have permissions to create:

   - EKS clusters and node groups
   - VPC, subnets, and networking resources
   - IAM roles and policies
   - S3 buckets
   - CloudWatch log groups

5. **Sufficient AWS Service Quotas** - Ensure your account has adequate quotas for:
   - EKS clusters
   - EC2 instances (especially GPU instances like g6e.2xlarge)
   - VPC resources
   - Elastic IPs (if using NAT gateways)

## What Gets Created

### Networking

- VPC with public and private subnets across multiple availability zones
- NAT Gateway for private subnet internet access
- Internet Gateway for public subnet access
- Route tables and security groups

### EKS Cluster

- EKS Auto Mode cluster (Kubernetes 1.34)
- Cluster endpoint with public and private access
- EKS addons:
  - metrics-server
  - aws-mountpoint-s3-csi-driver

### Compute Resources

- **Auto Mode Node Pools**: `general-purpose` and `system` pools managed by EKS
- **Custom GPU NodePool**: Additional Karpenter-managed GPU node pool with:
  - Support for GPU instance types (default: g6e.2xlarge)
  - Taints for GPU workloads
  - Optimized for AI/ML workloads
  - Auto-scaling based on demand

### Storage

- S3 bucket for model storage (named: `genai-models-<account-id>`)
- S3 CSI driver for mounting S3 buckets as Kubernetes volumes
- IAM roles and policies for S3 access
- Kubernetes PersistentVolume and PersistentVolumeClaim for model storage

### Observability

- **Kube Prometheus Stack** with:
  - Prometheus for metrics collection
  - Grafana for visualization (default password: `notforproductionuse`)
  - AlertManager for alerting
  - Node exporters and kube-state-metrics
- **Grafana Operator** for managing Grafana instances
- **Pre-configured Dashboards**:
  - vLLM metrics dashboard
  - Ray default dashboard
  - Ray Serve dashboard
  - Ray Serve deployment dashboard
  - DCGM (GPU metrics) dashboard

### IAM & Security

- EKS cluster IAM role
- Node IAM role with required policies
- S3 CSI driver IAM role
- Pod Identity associations for workload access to AWS services

## How to Execute

### 1. Navigate to the Terraform Directory

```bash
cd infra/workshops/genai-on-eks/terraform
```

### 2. Initialize Terraform

```bash
terraform init
```

This downloads the required provider plugins and modules.

### 3. Plan the Deployment

Review what Terraform will create:

```bash
terraform plan
```

### 4. Apply the Configuration

Deploy the infrastructure:

```bash
terraform apply
```

Type `yes` when prompted to confirm the deployment.

**Note**: The deployment typically takes 15-20 minutes to complete.

### 5. Configure kubectl

Once the cluster is created, configure kubectl to access it:

```bash
aws eks update-kubeconfig --name genai-workshop --region <your-region> --alias <cluster alias>
```

Replace `<your-region>` with your AWS region (e.g., `us-west-2`). Replace `<cluster alias>` with the desired alias for your kubeconfig.

### 7. Verify the Deployment

Check that the cluster is accessible:

```bash
kubectl get nodes
kubectl get pods -A
```

Access Grafana (port-forward to your local machine):

```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3000:3000
```

Then open http://localhost:3000 in your browser (username: `admin`, password: `notforproductionuse` or your custom password).

## Outputs

After successful deployment, Terraform provides several useful outputs:

- `cluster_name` - Name of the EKS cluster
- `cluster_endpoint` - EKS cluster API endpoint
- `cluster_certificate_authority_data` - Certificate authority data for cluster authentication
- `s3_bucket_name` - Name of the S3 bucket for model storage
- `s3_bucket_arn` - ARN of the S3 bucket
- `configure_kubectl` - Command to configure kubectl

View outputs:

```bash
terraform output
```

## Cleanup

To destroy all resources created by this Terraform configuration:

```bash
terraform destroy
```

Type `yes` when prompted to confirm the destruction.

**Warning**: This will permanently delete all resources, including the S3 bucket and any data stored in it.

## Cost Considerations

This infrastructure incurs AWS costs for:

- EKS cluster ($0.10/hour)
- EC2 instances (varies by instance type and count)
- NAT Gateway ($0.045/hour + data transfer)
- S3 storage and requests
- Data transfer

To minimize costs:

- Use `single_nat_gateway = true` (default)
- Set appropriate node pool limits
- Delete the infrastructure when not in use

## Troubleshooting

### Issue: Terraform fails with "insufficient capacity"

**Solution**: Try a different AWS region or instance type.

### Issue: kubectl cannot connect to cluster

**Solution**: Ensure you've run the `aws eks update-kubeconfig` command and have the correct AWS credentials configured.

### Issue: Pods are pending due to insufficient resources

**Solution**: Check Karpenter logs and ensure your AWS account has sufficient EC2 quotas for the requested instance types.

### Issue: S3 CSI driver pods are not running

**Solution**: Verify that the IAM role has the correct permissions and that the pod identity association is created.

## Additional Resources

- [GenAI on EKS Workshop](https://catalog.workshops.aws/genai-on-eks/)
- [EKS Auto Mode Documentation](https://docs.aws.amazon.com/eks/latest/userguide/automode.html)
- [Karpenter Documentation](https://karpenter.sh/)
- [AWS Mountpoint for S3 CSI Driver](https://github.com/awslabs/mountpoint-s3-csi-driver)

## Support

For issues related to this Terraform configuration, please open an issue in the repository.

For workshop-specific questions, refer to the [GenAI on EKS Workshop](https://catalog.workshops.aws/genai-on-eks/).
