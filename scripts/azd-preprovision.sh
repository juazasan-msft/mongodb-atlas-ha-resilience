#!/usr/bin/env sh
set -eu

. ./scripts/azd-env.sh

if [ -z "${LOCAL_PUBLIC_IP:-}" ]; then
  LOCAL_PUBLIC_IP="$(curl -fsSL https://api.ipify.org)"
  export LOCAL_PUBLIC_IP
fi

azd env set LOCAL_PUBLIC_IP "$LOCAL_PUBLIC_IP"
azd env set TF_VAR_environment_name "${AZURE_ENV_NAME:-atlas-ha-demo-aks}"
azd env set TF_VAR_location "${AZURE_LOCATION:-eastus}"
azd env set TF_VAR_local_ip_address "$LOCAL_PUBLIC_IP"
printf 'Allowed local public IP for ACR push: %s\n' "$LOCAL_PUBLIC_IP"
