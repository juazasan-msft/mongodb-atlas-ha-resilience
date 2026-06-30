# Deploy to AKS with azd

This guide deploys the project to AKS using `azd` and Terraform.

## Prerequisites

- Azure CLI authenticated with `az login`
- Azure Developer CLI authenticated with `azd auth login`
- Docker running locally
- Terraform available on `PATH`
- `kubectl` available on `PATH`

## Deploy

1. Create an azd environment:

   ```bash
   azd env new atlas-ha-demo-aks
   ```

2. Set the Azure subscription and region:

   ```bash
   az account list --query "[].{name:name,id:id,isDefault:isDefault}" -o table
   azd env set AZURE_SUBSCRIPTION_ID '<subscription-id>'
   azd env set AZURE_LOCATION eastus
   ```

   `azd provision` cannot run with interactive prompts disabled unless `AZURE_SUBSCRIPTION_ID` is already set.

3. Optional: override the AKS availability zones. The default is zones `1` and `3`.

   ```bash
   azd env set TF_VAR_availability_zones '["1","3"]'
   ```

4. Optional: use an external MongoDB or Atlas connection string. If omitted, deployment creates a 3-replica MongoDB StatefulSet in the `mongodb` namespace.

   ```bash
   azd env set MONGODB_URI '<mongodb-connection-string>'
   ```

5. Optional: enable Atlas control plane features.

   ```bash
   azd env set ATLAS_PUBLIC_KEY '<atlas-public-key>'
   azd env set ATLAS_PRIVATE_KEY '<atlas-private-key>'
   azd env set ATLAS_PROJECT_ID '<atlas-project-id>'
   azd env set ATLAS_CLUSTER_NAME '<atlas-cluster-name>'
   azd env set ENABLE_ATLAS_CONTROL_PLANE true
   azd env set ENABLE_DESTRUCTIVE_ACTIONS true
   ```

6. Provision infrastructure, build and push images, and deploy Kubernetes resources:

   ```bash
   azd up
   ```

## Optional parameters

Set these with `azd env set <name> <value>`. No Key Vault is required; azd stores environment values in a local `.azure/<environment>/.env` file, and `.azure/` is ignored by git.

### Terraform infrastructure parameters

| Parameter | Default | Description |
|---|---:|---|
| `TF_VAR_node_count` | `2` | Number of AKS nodes. |
| `TF_VAR_node_vm_size` | `Standard_D8ds_v5` | AKS node VM size. This is an Intel SKU with 32 GiB RAM and ephemeral OS disk support. |
| `TF_VAR_availability_zones` | `["1","3"]` | Availability zones for the AKS node pool. |
| `TF_VAR_kubernetes_version` | `null` | Kubernetes version. When unset, Azure selects the default supported version. |
| `TF_VAR_tags` | `{}` | Additional tags applied to Azure resources. |

These Terraform variables are set automatically by the azd pre-provision hook:

| Parameter | Default/source | Description |
|---|---|---|
| `LOCAL_PUBLIC_IP` | Detected with `https://api.ipify.org` unless already set | Source value for ACR public push access and AKS API access. Set this manually to override auto-detection. |
| `TF_VAR_environment_name` | `AZURE_ENV_NAME` | Used to derive resource names. |
| `TF_VAR_location` | `AZURE_LOCATION`, fallback `eastus` | Azure region for resources. |
| `TF_VAR_local_ip_address` | `LOCAL_PUBLIC_IP` | Local public IP allowed for ACR push and AKS API access. |

Examples:

```bash
azd env set TF_VAR_node_count 2
azd env set TF_VAR_node_vm_size Standard_D8ds_v5
azd env set TF_VAR_availability_zones '["1","3"]'
azd env set TF_VAR_kubernetes_version 1.30.6
azd env set TF_VAR_tags '{"workload":"atlas-ha-demo","env":"dev"}'
```

### Image build parameters

| Parameter | Default | Description |
|---|---|---|
| `IMAGE_TAG` | Current git short SHA, or `latest` outside git | Tag used for both pushed images and Kubernetes deployment rollout. |

Example:

```bash
azd env set IMAGE_TAG v1
```

### Application parameters

| Parameter | Default | Description |
|---|---|---|
| `MONGODB_URI` | In-cluster MongoDB replica set URI | If omitted, deploys the optional 3-replica MongoDB StatefulSet in the `mongodb` namespace. |
| `PORT` | `3001` | API container port. |
| `MONGODB_DB_NAME` | `atlas_ha_demo` | MongoDB database name. |
| `MONGODB_COLLECTION_NAME` | `resilience_events` | MongoDB collection name. |
| `APP_REGION` | `AZURE_LOCATION`, fallback `eastus` | Region displayed by the app and emitted in workload events. |
| `APP_CLOUD_PROVIDER` | `azure` | Cloud provider displayed by the app. |
| `ATLAS_PUBLIC_KEY` | unset | Atlas Admin API public key. |
| `ATLAS_PRIVATE_KEY` | unset | Atlas Admin API private key. |
| `ATLAS_PROJECT_ID` | empty string | Atlas project ID. |
| `ATLAS_CLUSTER_NAME` | empty string | Atlas cluster name. |
| `ATLAS_API_BASE_URL` | `https://cloud.mongodb.com/api/atlas/v2` | Atlas Admin API base URL. |
| `ENABLE_ATLAS_CONTROL_PLANE` | `false` | Enables Atlas cluster info and control-plane features. |
| `ENABLE_DESTRUCTIVE_ACTIONS` | `false` | Enables failover and outage actions. |
| `DEFAULT_READ_PREFERENCE` | `primary` | Default read preference for workloads. |
| `DEFAULT_WRITE_CONCERN` | `majority` | Default write concern for workloads. |
| `DEFAULT_WORKLOAD_CONCURRENCY` | `5` | Default number of workload workers. |
| `DEFAULT_WORKLOAD_INTERVAL_MS` | `200` | Default delay between workload operations per worker. |

Examples:

```bash
azd env set MONGODB_URI '<mongodb-connection-string>'
azd env set MONGODB_DB_NAME atlas_ha_demo
azd env set APP_REGION eastus
azd env set DEFAULT_READ_PREFERENCE secondaryPreferred
azd env set DEFAULT_WORKLOAD_CONCURRENCY 10
```

## What azd creates

- Terraform-managed Azure resource group
- AKS cluster with 2 Intel `Standard_D8ds_v5` nodes across zones `1` and `3` by default
- VNet with an AKS subnet and NAT Gateway for Internet egress
- Dedicated private endpoint subnet with NSG and private endpoint network policies enabled
- Premium Azure Container Registry with:
  - Private endpoint in the VNet
  - Public network access restricted to your detected local public IP
- AKS API server access restricted to your detected local public IP
- Kubernetes `atlas-demo` namespace with one `api` pod and one `web` pod
- Optional Kubernetes `mongodb` namespace with a 3-replica MongoDB StatefulSet
- Public HTTP `LoadBalancer` service for the web app

## Notes

The pre-provision hook detects your local public IP and stores it in `LOCAL_PUBLIC_IP` and `TF_VAR_local_ip_address`. That IP is used for both ACR public push access and AKS API server access. If your public IP changes, run:

```bash
azd provision
azd deploy
```

The pre-deploy hook runs `az acr login`, builds both local Docker images, pushes them to ACR, and stores the image tag in the azd environment.

To print the current app endpoint after deployment:

```bash
kubectl get service web -n atlas-demo -o jsonpath='http://{.status.loadBalancer.ingress[0].ip}{"\n"}'
```

## Clean up

```bash
azd down
```
