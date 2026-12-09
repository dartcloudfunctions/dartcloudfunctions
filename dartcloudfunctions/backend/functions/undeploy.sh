#!/bin/bash
set -euo pipefail
GCP_WIF_CRED_FILE=""
GCP_WIF_CLOUDSDK_CONFIG=""

cleanup_gcp_wif_auth() {
  if [ -n "$GCP_WIF_CRED_FILE" ] && [ -f "$GCP_WIF_CRED_FILE" ]; then
    rm -f "$GCP_WIF_CRED_FILE"
  fi
  if [ -n "$GCP_WIF_CLOUDSDK_CONFIG" ] && [ -d "$GCP_WIF_CLOUDSDK_CONFIG" ]; then
    rm -rf "$GCP_WIF_CLOUDSDK_CONFIG"
  fi
}

trap cleanup_gcp_wif_auth EXIT

if [ $# -lt 1 ]; then
  echo "Usage:"
  echo "./undeploy.sh <aws|azure|gcp> key=value ..."
  exit 1
fi

CLOUD=$1
shift

for arg in "$@"; do
  export "$arg"
done

configure_gcp_wif_auth() {
  if [ -z "${GCP_WIF_PROVIDER_RESOURCE:-}" ] || [ -z "${GCP_WIF_SERVICE_ACCOUNT:-}" ]; then
    echo "GCP undeploy requires GCP_WIF_PROVIDER_RESOURCE and GCP_WIF_SERVICE_ACCOUNT."
    echo "Ambient gcloud authentication is disabled."
    exit 1
  fi

  token_source="${GKE_SERVICE_ACCOUNT_TOKEN_FILE:-/var/run/secrets/kubernetes.io/serviceaccount/token}"
  if [ ! -f "$token_source" ]; then
    echo "GKE service account token file not found: $token_source"
    exit 1
  fi

  GCP_WIF_CLOUDSDK_CONFIG="$(mktemp -d)"
  export CLOUDSDK_CONFIG="$GCP_WIF_CLOUDSDK_CONFIG"
  export CLOUDSDK_CORE_DISABLE_PROMPTS=1

  GCP_WIF_CRED_FILE="$(mktemp)"
  gcloud iam workload-identity-pools create-cred-config \
    "$GCP_WIF_PROVIDER_RESOURCE" \
    --service-account="$GCP_WIF_SERVICE_ACCOUNT" \
    --credential-source-file="$token_source" \
    --output-file="$GCP_WIF_CRED_FILE"

  # Use the generated external-account credential directly. gcloud auth login
  # can prompt when a cached account already exists in the runner.
  export GOOGLE_APPLICATION_CREDENTIALS="$GCP_WIF_CRED_FILE"
  export CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE="$GCP_WIF_CRED_FILE"
  gcloud auth print-access-token --quiet >/dev/null
}

undeploy_aws() {
  echo "=== AWS Undeploy ==="

  if [ -z "${AWS_ROLE_ARN:-}" ] || [ -z "${AWS_REGION:-}" ]; then
    echo "AWS OIDC environment not configured in pod"
    echo "Required env:"
    echo "  AWS_ROLE_ARN"
    echo "  AWS_REGION"
    exit 1
  fi

  if [ -z "${function_name:-}" ] || [ -z "${region:-}" ]; then
    echo "Missing AWS undeploy parameters"
    echo "Required:"
    echo "  function_name"
    echo "  region"
    exit 1
  fi

  echo "Authenticating to AWS via OIDC..."
  aws sts get-caller-identity >/dev/null
  echo "AWS authentication successful"

  echo "Deleting Lambda function URL config if present..."
  aws lambda delete-function-url-config \
    --function-name "$function_name" \
    --region "$region" >/dev/null 2>&1 || true

  echo "Removing public invoke permission if present..."
  aws lambda remove-permission \
    --function-name "$function_name" \
    --statement-id FunctionURLAllowPublicAccess \
    --region "$region" >/dev/null 2>&1 || true

  echo "Deleting Lambda function..."
  aws lambda delete-function \
    --function-name "$function_name" \
    --region "$region"

  echo "AWS undeploy completed"
}

undeploy_gcp() {
  echo "=== GCP Undeploy ==="

  if [ -z "${project_id:-}" ]; then
    echo "Missing GCP undeploy parameters"
    echo "Required:"
    echo "  project_id"
    exit 1
  fi

  configure_gcp_wif_auth
  gcloud config set project "$project_id" >/dev/null

  mode="${mode:-gke}"
  if [ "$mode" = "cloud_run" ]; then
    if [ -z "${service_name:-}" ] || [ -z "${region:-}" ]; then
      echo "Missing GCP Cloud Run undeploy parameters"
      echo "Required:"
      echo "  service_name"
      echo "  region"
      exit 1
    fi

    echo "Deleting Cloud Run service..."
    gcloud run services delete "$service_name" \
      --region "$region" \
      --platform managed \
      --quiet
  else
    if [ -z "${namespace:-}" ] || [ -z "${deployment_name:-}" ]; then
      echo "Missing GCP GKE undeploy parameters"
      echo "Required:"
      echo "  namespace"
      echo "  deployment_name"
      exit 1
    fi

    echo "Deleting GKE deployment..."
    kubectl -n "$namespace" delete "deployment/$deployment_name" --ignore-not-found=true
  fi

  echo "GCP undeploy completed"
}

undeploy_azure() {
  echo "Azure undeploy is handled by the Dart Azure ARM service, not this shell script."
}

case "$CLOUD" in
  aws)
    undeploy_aws
    ;;
  gcp)
    undeploy_gcp
    ;;
  azure)
    undeploy_azure
    ;;
  *)
    echo "Invalid cloud. Use aws, azure, or gcp"
    exit 1
    ;;
esac
