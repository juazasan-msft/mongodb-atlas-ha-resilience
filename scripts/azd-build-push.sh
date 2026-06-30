#!/usr/bin/env sh
set -eu

. ./scripts/azd-env.sh

if [ -z "${AZURE_CONTAINER_REGISTRY_NAME:-}" ] || [ -z "${AZURE_CONTAINER_REGISTRY_ENDPOINT:-}" ]; then
  echo "ACR outputs are missing. Run azd provision first." >&2
  exit 1
fi

if [ -z "${IMAGE_TAG:-}" ]; then
  if command -v git >/dev/null 2>&1; then
    IMAGE_TAG="$(git rev-parse --short HEAD 2>/dev/null || echo latest)"
  else
    IMAGE_TAG="latest"
  fi
fi

az acr login --name "$AZURE_CONTAINER_REGISTRY_NAME"

api_image="$AZURE_CONTAINER_REGISTRY_ENDPOINT/atlas-ha-demo-api:$IMAGE_TAG"
web_image="$AZURE_CONTAINER_REGISTRY_ENDPOINT/atlas-ha-demo-web:$IMAGE_TAG"

docker build -f docker/Dockerfile.api -t "$api_image" .
docker build -f docker/Dockerfile.web -t "$web_image" .
docker push "$api_image"
docker push "$web_image"

azd env set IMAGE_TAG "$IMAGE_TAG"
printf 'Published images with tag %s\n' "$IMAGE_TAG"
