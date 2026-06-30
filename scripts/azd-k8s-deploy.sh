#!/usr/bin/env sh
set -eu

. ./scripts/azd-env.sh

app_namespace="atlas-demo"
mongo_namespace="mongodb"

if [ -z "${AZURE_AKS_CLUSTER_NAME:-}" ] || [ -z "${AZURE_AKS_RESOURCE_GROUP:-}" ]; then
  echo "AKS outputs are missing. Run azd provision first." >&2
  exit 1
fi

if [ -z "${AZURE_CONTAINER_REGISTRY_ENDPOINT:-}" ]; then
  echo "ACR endpoint output is missing. Run azd provision first." >&2
  exit 1
fi

image_tag="${IMAGE_TAG:-latest}"
api_image="$AZURE_CONTAINER_REGISTRY_ENDPOINT/atlas-ha-demo-api:$image_tag"
web_image="$AZURE_CONTAINER_REGISTRY_ENDPOINT/atlas-ha-demo-web:$image_tag"

kubeconfig="$(mktemp)"
trap 'rm -f "$kubeconfig"' EXIT

az aks get-credentials \
  --resource-group "$AZURE_AKS_RESOURCE_GROUP" \
  --name "$AZURE_AKS_CLUSTER_NAME" \
  --file - > "$kubeconfig"
chmod 600 "$kubeconfig"
export KUBECONFIG="$kubeconfig"

kubectl apply -f k8s/app/namespace.yaml

mongo_uri="${MONGODB_URI:-}"
if [ -z "$mongo_uri" ]; then
  kubectl apply -f k8s/mongodb/namespace.yaml
  kubectl apply -f k8s/mongodb
  kubectl rollout status statefulset/mongodb -n "$mongo_namespace" --timeout=300s

  kubectl exec -n "$mongo_namespace" mongodb-0 -- mongosh --quiet --eval '
    try {
      rs.initiate({
        _id: "rs0",
        members: [
          { _id: 0, host: "mongodb-0.mongodb-headless.mongodb.svc.cluster.local:27017" },
          { _id: 1, host: "mongodb-1.mongodb-headless.mongodb.svc.cluster.local:27017" },
          { _id: 2, host: "mongodb-2.mongodb-headless.mongodb.svc.cluster.local:27017" }
        ]
      });
    } catch (e) {
      if (!String(e).includes("already initialized")) { throw e; }
    }
  '

  mongo_uri='mongodb://mongodb-0.mongodb-headless.mongodb.svc.cluster.local:27017,mongodb-1.mongodb-headless.mongodb.svc.cluster.local:27017,mongodb-2.mongodb-headless.mongodb.svc.cluster.local:27017/atlas_ha_demo?replicaSet=rs0&retryWrites=true&w=majority'
fi

kubectl create configmap atlas-demo-api-config \
  --namespace "$app_namespace" \
  --from-literal=PORT="${PORT:-3001}" \
  --from-literal=MONGODB_DB_NAME="${MONGODB_DB_NAME:-atlas_ha_demo}" \
  --from-literal=MONGODB_COLLECTION_NAME="${MONGODB_COLLECTION_NAME:-resilience_events}" \
  --from-literal=APP_REGION="${APP_REGION:-${AZURE_LOCATION:-eastus}}" \
  --from-literal=APP_CLOUD_PROVIDER="${APP_CLOUD_PROVIDER:-azure}" \
  --from-literal=ATLAS_PROJECT_ID="${ATLAS_PROJECT_ID:-}" \
  --from-literal=ATLAS_CLUSTER_NAME="${ATLAS_CLUSTER_NAME:-}" \
  --from-literal=ATLAS_API_BASE_URL="${ATLAS_API_BASE_URL:-https://cloud.mongodb.com/api/atlas/v2}" \
  --from-literal=ENABLE_ATLAS_CONTROL_PLANE="${ENABLE_ATLAS_CONTROL_PLANE:-false}" \
  --from-literal=ENABLE_DESTRUCTIVE_ACTIONS="${ENABLE_DESTRUCTIVE_ACTIONS:-false}" \
  --from-literal=DEFAULT_READ_PREFERENCE="${DEFAULT_READ_PREFERENCE:-primary}" \
  --from-literal=DEFAULT_WRITE_CONCERN="${DEFAULT_WRITE_CONCERN:-majority}" \
  --from-literal=DEFAULT_WORKLOAD_CONCURRENCY="${DEFAULT_WORKLOAD_CONCURRENCY:-5}" \
  --from-literal=DEFAULT_WORKLOAD_INTERVAL_MS="${DEFAULT_WORKLOAD_INTERVAL_MS:-200}" \
  --dry-run=client -o yaml | kubectl apply -f -

secret_args="--from-literal=MONGODB_URI=$mongo_uri"
if [ -n "${ATLAS_PUBLIC_KEY:-}" ]; then
  secret_args="$secret_args --from-literal=ATLAS_PUBLIC_KEY=$ATLAS_PUBLIC_KEY"
fi
if [ -n "${ATLAS_PRIVATE_KEY:-}" ]; then
  secret_args="$secret_args --from-literal=ATLAS_PRIVATE_KEY=$ATLAS_PRIVATE_KEY"
fi

# shellcheck disable=SC2086
kubectl create secret generic atlas-demo-api-secrets \
  --namespace "$app_namespace" \
  $secret_args \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f k8s/app
kubectl set image deployment/api api="$api_image" -n "$app_namespace"
kubectl set image deployment/web web="$web_image" -n "$app_namespace"

kubectl rollout status deployment/api -n "$app_namespace" --timeout=300s
kubectl rollout status deployment/web -n "$app_namespace" --timeout=300s

printf '\nApplication endpoint:\n'
kubectl get service web -n "$app_namespace" -o jsonpath='http://{.status.loadBalancer.ingress[0].ip}{"\n"}'
