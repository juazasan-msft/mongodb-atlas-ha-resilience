# Deploy to Azure Container Apps with azd

This guide deploys the project to Azure Container Apps using Azure Developer CLI (`azd`) and Terraform. MongoDB is assumed to be provisioned out of band, and the API uses the connection string supplied in `MONGODB_URI`.

## Prerequisites

- Azure CLI authenticated with `az login`
- Azure Developer CLI authenticated with `azd auth login`
- Docker running locally
- Terraform available on `PATH`
- A MongoDB Atlas cluster or MongoDB-compatible endpoint
- A MongoDB database user with access to the target database

## Deploy

1. Create an azd environment:

   ```bash
   azd env new atlas-ha-demo-aca
   ```

2. Set the Azure subscription and region. `azd` resolves and stores the
   subscription and location automatically; set them explicitly to run
   non-interactively:

   ```bash
   az account list --query "[].{name:name,id:id,isDefault:isDefault}" -o table
   azd env set AZURE_SUBSCRIPTION_ID '<subscription-id>'
   azd env set AZURE_LOCATION eastus
   ```

3. Set the external MongoDB connection string. This value is required:

   ```bash
   azd env set MONGODB_URI '<mongodb-connection-string>'
   ```

4. Optional: enable Atlas control plane features.

   ```bash
   azd env set TF_VAR_atlas_public_key '<atlas-public-key>'
   azd env set TF_VAR_atlas_private_key '<atlas-private-key>'
   azd env set TF_VAR_atlas_project_id '<atlas-project-id>'
   azd env set TF_VAR_atlas_cluster_name '<atlas-cluster-name>'
   azd env set TF_VAR_enable_atlas_control_plane true
   azd env set TF_VAR_enable_destructive_actions true
   ```

5. Provision infrastructure and deploy:

   ```bash
   azd up
   ```

   During `azd provision`, `azd` substitutes the environment values into
   `infra/main.tfvars.json` and runs Terraform. Terraform:
   - Auto-detects the deploying machine's public IP (via the `http` provider) and
     allows it through the ACR firewall. Override with
     `azd env set TF_VAR_local_ip_address '<ip>'`.
   - Applies defaults declared in `infra/variables.tf` for every optional value.
   - Fails early with a clear message if `MONGODB_URI` is missing.
   - Creates all Azure infrastructure.

   During `azd deploy`, `azd` builds and pushes the API and web containers to
   Azure Container Registry and updates the Container Apps.

## Optional parameters

Optional values use defaults declared in `infra/variables.tf`. To override one,
set the matching Terraform variable in the azd environment with the `TF_VAR_`
prefix (`azd` passes these through to Terraform). Only `MONGODB_URI`,
`AZURE_SUBSCRIPTION_ID`, `AZURE_LOCATION`, and `AZURE_ENV_NAME` are consumed
directly from the azd environment via `infra/main.tfvars.json`.

| Terraform variable | Default | Description |
|---|---|---|
| `local_ip_address` | Auto-detected via `https://api.ipify.org` | Public IP allowed to push images to ACR. Override to skip auto-detection. |
| `port` | `3001` | API container port. |
| `mongodb_db_name` | `atlas_ha_demo` | MongoDB database name. |
| `mongodb_collection_name` | `resilience_events` | MongoDB collection name. |
| `app_region` | Deployment location | Region displayed by the app and emitted in workload events. |
| `app_cloud_provider` | `azure` | Cloud provider displayed by the app. |
| `atlas_public_key` | empty string | Atlas Admin API public key. |
| `atlas_private_key` | empty string | Atlas Admin API private key. |
| `atlas_project_id` | empty string | Atlas project ID. |
| `atlas_cluster_name` | empty string | Atlas cluster name. |
| `atlas_api_base_url` | `https://cloud.mongodb.com/api/atlas/v2` | Atlas Admin API base URL. |
| `enable_atlas_control_plane` | `false` | Enables Atlas cluster info and control-plane features. |
| `enable_destructive_actions` | `false` | Enables failover and outage actions. |
| `default_read_preference` | `primary` | Default read preference for workloads. |
| `default_write_concern` | `majority` | Default write concern for workloads. |
| `default_workload_concurrency` | `5` | Default number of workload workers. |
| `default_workload_interval_ms` | `200` | Default delay between workload operations per worker. |

Examples:

```bash
azd env set TF_VAR_mongodb_db_name atlas_ha_demo
azd env set TF_VAR_default_workload_concurrency 10
azd env set TF_VAR_enable_atlas_control_plane true
```

## What azd creates

- Terraform-managed Azure resource group
- VNet with:
  - Container Apps infrastructure subnet delegated to `Microsoft.App/environments`
  - Private endpoint subnet sized for ACR now and future Atlas Private Link
  - Network Security Group associated to each subnet
  - Private endpoint subnet network policies enabled so the subnet NSG applies to private endpoint traffic
  - NAT Gateway associated to the Container Apps subnet for Internet egress
- Log Analytics Workspace for diagnostics logs
- Diagnostic settings for Container Apps Environment and Container Apps that send all logs, including HTTP/ingress logs, to Log Analytics
- No Container Apps metrics exported to Log Analytics
- Azure Container Apps Environment integrated with the VNet using workload profiles
- Premium Azure Container Registry with:
  - Private endpoint in the VNet
  - Private DNS zone for `privatelink.azurecr.io`
  - Public network access restricted to the deploying machine's auto-detected public IP so local `azd deploy` can push images
- Internal API Container App with one replica by default
- Internal API ingress enabled with target port `3001`, with no public API ingress
- API reached by the web app over HTTPS on the ACA ingress default port `443`; ACA forwards to target port `3001`
- Public web Container App with external HTTPS ingress on `443`, forwarding to nginx target port `80`
- Web Container App `API_URL` set to the API app's HTTPS internal ingress URL with no explicit port so nginx proxies `/api/*` and SSE traffic privately

## Atlas network access

If your Atlas project uses an IP access list, allow the deployment's NAT Gateway public IP after provisioning. The API Container App uses that address for outbound connections to MongoDB.

If your public IP changes, re-run provisioning so Terraform re-detects it and updates the ACR firewall:

```bash
azd provision
azd deploy
```

The ACR public endpoint remains enabled but firewall-restricted to your public IP. Disabling public network access entirely would prevent local `azd deploy` image pushes unless you deploy from a private agent inside the VNet.

## Future Atlas Private Link

The initial deployment does not create the Atlas Private Link connection. The private endpoint subnet is sized and secured so an Atlas private endpoint can be added later without recreating the VNet or Container Apps environment.

Atlas Private Link on Azure uses a manual two-sided flow: Atlas creates the Private Link Service, Azure creates a private endpoint to that service, and Atlas finalizes the endpoint after you provide the Azure private endpoint details. After that, update `MONGODB_URI` to the Atlas private-endpoint connection string.

## Future Azure Front Door

Use Azure Front Door Standard when you add global public exposure, custom domains, or WAF. The web Container App can stay externally reachable; restrict its ingress to Front Door with the `AzureFrontDoor.Backend` service tag and `X-Azure-FDID` header validation. Front Door Premium Private Link is not required for this design.

## Open the app

After deployment, get the web endpoint from azd environment outputs:

```bash
azd env get-values | grep WEB
```

Open the web URL in a browser. The API app is internal and is reached only through the web app's nginx proxy.

The web container relies on the `API_URL` environment variable consumed by `docker/nginx.conf.template`. For ACA this value must be the API Container App's `https://` internal ingress FQDN with no explicit port, not `http://` and not a public URL.

## Redeploy after code changes

```bash
azd deploy
```

## Clean up

```bash
azd down
```
