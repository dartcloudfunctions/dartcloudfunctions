#!/bin/bash
set -e

SCRIPT_PATH=$(readlink -f "${BASH_SOURCE[0]}")
SCRIPT_DIR=$(cd "$(dirname "$SCRIPT_PATH")" && pwd)
APP_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
API_DIR="$APP_ROOT/api"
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

########################################
# Usage
########################################
if [ $# -lt 2 ]; then
  echo "Usage:"
  echo "./deploy.sh <aws|azure|gcp> <zipfile> key=value ..."
  exit 1
fi

CLOUD=$1
ZIP_FILE=$2
shift 2

########################################
# Parse key=value arguments
########################################
for arg in "$@"; do
  export "$arg"
done

########################################
# Common setup
########################################
WORKDIR="/tmp/deploy"
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"

unzip -q "$ZIP_FILE" -d "$WORKDIR"

sanitize_docker_repository() {
  local value="$1"
  value=$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')
  value=$(printf '%s' "$value" | sed -E 's/[^a-z0-9._-]+/-/g; s/[-._]{2,}/-/g; s/^[-._]+//; s/[-._]+$//')
  value="${value:0:128}"
  value=$(printf '%s' "$value" | sed -E 's/[-._]+$//')
  if [ -z "$value" ]; then
    value="dcf-function"
  fi
  printf '%s' "$value"
}

configure_gcp_wif_auth() {
  if [ -z "${GCP_WIF_PROVIDER_RESOURCE:-}" ] || [ -z "${GCP_WIF_SERVICE_ACCOUNT:-}" ]; then
    echo "GCP deployment requires GCP_WIF_PROVIDER_RESOURCE and GCP_WIF_SERVICE_ACCOUNT."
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

########################################
# FIX: Handle Windows ZIP (single root folder)
########################################
ROOT_ITEMS=$(ls -1 "$WORKDIR" | wc -l)

if [ "$ROOT_ITEMS" -eq 1 ]; then
  SINGLE_ITEM=$(ls "$WORKDIR")
  if [ -d "$WORKDIR/$SINGLE_ITEM" ]; then
    echo "Detected single root folder inside ZIP: $SINGLE_ITEM"
    WORKDIR="$WORKDIR/$SINGLE_ITEM"
  fi
fi

echo "Final build context: $WORKDIR"

print_build_context() {
  echo "Build context files:"
  find "$WORKDIR" -maxdepth 2 -type f | sort | sed "s|^$WORKDIR/||"
}

pubspec_has_sdk_constraint() {
  (
    cd "$API_DIR"
    dart run bin/pubspec_validator.dart "$1"
  )
}

validate_build_context() {
  local missing=()

  if [ ! -f "$WORKDIR/Dockerfile" ]; then
    missing+=("Dockerfile")
  fi

  if [ ! -f "$WORKDIR/pubspec.yaml" ]; then
    missing+=("pubspec.yaml")
  fi

  if ! find "$WORKDIR" -type f -name "*.dart" | grep -q .; then
    missing+=("*.dart")
  fi

  if [ "${#missing[@]}" -gt 0 ]; then
    print_build_context
    echo "Deployment artifact is incomplete. Missing required files: ${missing[*]}"
    exit 1
  fi

  if ! pubspec_has_sdk_constraint "$WORKDIR/pubspec.yaml"; then
    print_build_context
    echo "Deployment artifact contains an invalid pubspec.yaml. See validation output above."
    exit 1
  fi
}

print_build_context
validate_build_context

########################################
# AWS DEPLOY (OIDC via pod env)
########################################
deploy_aws() {
  echo "=== AWS Deployment ==="

  ########################################
  # Auth (uses pod-provided env)
  ########################################
  if [ -z "$AWS_ROLE_ARN" ] || [ -z "$AWS_WEB_IDENTITY_TOKEN_FILE" ] || [ -z "$AWS_REGION" ]; then
    echo "AWS OIDC environment not configured in pod"
    echo "Required env:"
    echo "  AWS_ROLE_ARN"
    echo "  AWS_WEB_IDENTITY_TOKEN_FILE"
    echo "  AWS_REGION"
    exit 1
  fi

  echo "Authenticating to AWS via OIDC..."
  aws sts get-caller-identity >/dev/null
  echo "AWS authentication successful"

  ########################################
  # Deployment params (from CLI)
  ########################################
  if [ -z "$region" ] || [ -z "$bucket" ] || [ -z "$codebuild_project" ] || [ -z "${ecr_repository_uri:-}" ] || [ -z "${lambda_execution_role_arn:-}" ] || [ -z "${function_name:-}" ]; then
    echo "Missing AWS parameters"
    echo "Required:"
    echo "  region"
    echo "  bucket"
    echo "  codebuild_project"
    echo "  ecr_repository_uri"
    echo "  lambda_execution_role_arn"
    echo "  function_name"
    exit 1
  fi

  KEY="builds/app.zip"
  CODEBUILD_BUILDSPEC_PATH="${AWS_CODEBUILD_BUILDSPEC_PATH:-$SCRIPT_DIR/aws/codebuild/buildspec.lambda-container.yml}"

  if [ ! -f "$CODEBUILD_BUILDSPEC_PATH" ]; then
    echo "Missing AWS CodeBuild buildspec: $CODEBUILD_BUILDSPEC_PATH"
    exit 1
  fi

  echo "Uploading to S3..."
  aws s3 cp "$ZIP_FILE" "s3://$bucket/$KEY" --region "$region"

  echo "Triggering CodeBuild..."
  BUILD_ID=$(aws codebuild start-build \
    --project-name "$codebuild_project" \
    --region "$region" \
    --buildspec-override "file://$CODEBUILD_BUILDSPEC_PATH" \
    --environment-variables-override \
      name=S3_BUCKET,value="$bucket",type=PLAINTEXT \
      name=S3_KEY,value="$KEY",type=PLAINTEXT \
      name=FUNCTION_NAME,value="$function_name",type=PLAINTEXT \
      name=AWS_REGION,value="$region",type=PLAINTEXT \
      name=ECR_REPOSITORY_URI,value="$ecr_repository_uri",type=PLAINTEXT \
      name=LAMBDA_EXECUTION_ROLE_ARN,value="$lambda_execution_role_arn",type=PLAINTEXT \
    --query 'build.id' \
    --output text)

  if [ -z "$BUILD_ID" ] || [ "$BUILD_ID" == "None" ]; then
    echo "Failed to receive CodeBuild build ID"
    exit 1
  fi

  echo "CodeBuild build ID: $BUILD_ID"
  echo "Waiting for CodeBuild completion..."

  while true; do
    STATUS=$(aws codebuild batch-get-builds \
      --ids "$BUILD_ID" \
      --region "$region" \
      --query 'builds[0].buildStatus' \
      --output text)

    echo "CodeBuild status: $STATUS"
    case "$STATUS" in
      SUCCEEDED)
        echo "AWS deployment build completed successfully"
        break
        ;;
      FAILED|FAULT|STOPPED|TIMED_OUT)
        echo "AWS deployment build failed with status: $STATUS"
        exit 1
        ;;
      *)
        sleep 10
        ;;
    esac
  done

  echo "DCF_RUNTIME_TARGET=lambda"
  echo "DCF_FUNCTION_NAME=$function_name"
  echo "DCF_REGION=$region"
  echo "DCF_BUCKET=$bucket"
  echo "DCF_CODEBUILD_PROJECT=$codebuild_project"
  echo "DCF_ECR_REPOSITORY_URI=$ecr_repository_uri"
  echo "DCF_LAMBDA_EXECUTION_ROLE_ARN=$lambda_execution_role_arn"

  FUNCTION_URL=$(aws lambda get-function-url-config \
    --function-name "$function_name" \
    --region "$region" \
    --query 'FunctionUrl' \
    --output text 2>/dev/null || true)

  if [ -n "$FUNCTION_URL" ] && [ "$FUNCTION_URL" != "None" ]; then
    echo "DCF_ENDPOINT=$FUNCTION_URL"
  fi
}

########################################
# AZURE DEPLOY (Workload Identity)
########################################
deploy_azure() {
  echo "=== Azure Deployment ==="

  ########################################
  # Auth (uses pod-provided env)
  ########################################
  if [ -z "$AZURE_CLIENT_ID" ] || [ -z "$AZURE_TENANT_ID" ] || [ -z "$AZURE_FEDERATED_TOKEN_FILE" ]; then
    echo "Azure OIDC environment not configured in pod"
    echo "Required env:"
    echo "  AZURE_CLIENT_ID"
    echo "  AZURE_TENANT_ID"
    echo "  AZURE_FEDERATED_TOKEN_FILE"
    exit 1
  fi

  echo "Authenticating to Azure via Workload Identity..."
  az login \
    --service-principal \
    --username "$AZURE_CLIENT_ID" \
    --tenant "$AZURE_TENANT_ID" \
    --federated-token "$(cat $AZURE_FEDERATED_TOKEN_FILE)" \
    --allow-no-subscriptions >/dev/null

  echo "Azure authentication successful"

  ########################################
  # Deployment params (from CLI)
  ########################################
  # Keep the Azure app name separate from the ACR repository.
  if [ -z "$repository" ] && [ -n "$app_name" ]; then
    repository="$app_name"
  fi

  RAW_REPOSITORY="$repository"
  repository=$(sanitize_docker_repository "$repository")

  if [ -z "$app_name" ]; then
    app_name="$repository"
  fi

  if [ -z "$subscription_id" ] || [ -z "$resource_group" ] || [ -z "$acr_name" ] || [ -z "$repository" ]; then
    echo "Missing Azure parameters"
    echo "Required:"
    echo "  subscription_id"
    echo "  resource_group"
    echo "  acr_name"
    echo "  repository (or app_name)"
    exit 1
  fi

  az account set --subscription "$subscription_id"

  ACR_LOGIN_SERVER=$(az acr show \
    --name "$acr_name" \
    --resource-group "$resource_group" \
    --query loginServer \
    -o tsv 2>/dev/null || true)

  if [ -z "$ACR_LOGIN_SERVER" ]; then
    ACR_LOGIN_SERVER=$(printf '%s.azurecr.io' "$acr_name" | tr '[:upper:]' '[:lower:]')
  fi

  ########################################
  # Image tag (latest) + build
  ########################################
  IMAGE_TAG="$repository:latest"
  IMAGE_REF="$ACR_LOGIN_SERVER/$IMAGE_TAG"

  echo "Starting ACR build and waiting for completion..."
  if [ -n "$RAW_REPOSITORY" ] && [ "$RAW_REPOSITORY" != "$repository" ]; then
    echo "Sanitized Azure image repository: $RAW_REPOSITORY -> $repository"
  fi
  echo "App name: $app_name"
  echo "Image: $IMAGE_TAG"
  echo "Build context: $WORKDIR"

  az acr build \
    --registry "$acr_name" \
    --image "$IMAGE_TAG" \
    "$WORKDIR"

  echo "ACR build completed"
  echo "Updating App Service container configuration..."

  ACR_ADMIN_ENABLED=$(az acr show \
    --name "$acr_name" \
    --resource-group "$resource_group" \
    --query adminUserEnabled \
    -o tsv 2>/dev/null || echo "false")
  ACR_ADMIN_ENABLED=$(printf '%s' "$ACR_ADMIN_ENABLED" | tr '[:upper:]' '[:lower:]')

  if [ "$ACR_ADMIN_ENABLED" = "true" ]; then
    ACR_USERNAME=$(az acr credential show \
      --name "$acr_name" \
      --resource-group "$resource_group" \
      --query username \
      -o tsv)
    ACR_PASSWORD=$(az acr credential show \
      --name "$acr_name" \
      --resource-group "$resource_group" \
      --query "passwords[0].value" \
      -o tsv)

    az webapp config container set \
      --name "$app_name" \
      --resource-group "$resource_group" \
      --docker-custom-image-name "$IMAGE_REF" \
      --docker-registry-server-url "https://$ACR_LOGIN_SERVER" \
      --docker-registry-server-user "$ACR_USERNAME" \
      --docker-registry-server-password "$ACR_PASSWORD" >/dev/null
  else
    echo "ACR admin user is disabled; updating App Service image without registry credentials."
    echo "If the Web App does not already have AcrPull access or saved registry credentials, container startup can still fail."

    az webapp config container set \
      --name "$app_name" \
      --resource-group "$resource_group" \
      --docker-custom-image-name "$IMAGE_REF" \
      --docker-registry-server-url "https://$ACR_LOGIN_SERVER" >/dev/null
  fi

  echo "Ensuring App Service routes traffic to container port 8080..."
  az webapp config appsettings set \
    --name "$app_name" \
    --resource-group "$resource_group" \
    --settings WEBSITES_PORT=8080 >/dev/null

  echo "Restarting App Service..."
  az webapp restart \
    --name "$app_name" \
    --resource-group "$resource_group" >/dev/null

  WEBAPP_HOSTNAME=$(az webapp show \
    --name "$app_name" \
    --resource-group "$resource_group" \
    --query defaultHostName \
    -o tsv)
  WEBAPP_STATE=$(az webapp show \
    --name "$app_name" \
    --resource-group "$resource_group" \
    --query state \
    -o tsv)
  CONFIGURED_IMAGE=$(az webapp config show \
    --name "$app_name" \
    --resource-group "$resource_group" \
    --query linuxFxVersion \
    -o tsv)
  EXPECTED_LINUX_FX="DOCKER|$IMAGE_REF"

  if [ "$(printf '%s' "$CONFIGURED_IMAGE" | tr '[:upper:]' '[:lower:]')" != "$(printf '%s' "$EXPECTED_LINUX_FX" | tr '[:upper:]' '[:lower:]')" ]; then
    echo "App Service image verification failed"
    echo "Expected linuxFxVersion: $EXPECTED_LINUX_FX"
    echo "Actual linuxFxVersion:   $CONFIGURED_IMAGE"
    exit 1
  fi

  echo "App Service image updated"
  echo "Configured runtime image: $CONFIGURED_IMAGE"
  echo "App Service state: $WEBAPP_STATE"
  echo "Endpoint: https://$WEBAPP_HOSTNAME"
  echo "DCF_IMAGE_REF=$IMAGE_REF"
  echo "DCF_CONFIGURED_IMAGE=$CONFIGURED_IMAGE"
  echo "DCF_APP_STATE=$WEBAPP_STATE"
  echo "DCF_RUNTIME_TARGET=azure_arm"
  echo "DCF_APP_NAME=$app_name"
  echo "DCF_IMAGE_REPOSITORY=$repository"
  echo "DCF_RESOURCE_GROUP=$resource_group"
  echo "DCF_ACR_NAME=$acr_name"
  echo "DCF_SUBSCRIPTION_ID=$subscription_id"
  echo "DCF_ENDPOINT=https://$WEBAPP_HOSTNAME"
  echo "App Service container configuration update completed."
  echo "Container pull/startup may still continue asynchronously after the restart."
}

########################################
# GCP DEPLOY (Artifact Registry build/push + runtime rollout)
########################################
deploy_gcp() {
  echo "=== GCP Deployment ==="

  if [ -z "${runtime_target:-}" ]; then
    echo "Missing GCP parameters"
    echo "Required:"
    echo "  runtime_target"
    exit 1
  fi

  runtime_target=$(printf '%s' "$runtime_target" | tr '[:upper:]' '[:lower:]' | tr '-' '_')
  access_mode="${access_mode:-private}"
  access_mode=$(printf '%s' "$access_mode" | tr '[:upper:]' '[:lower:]' | tr '-' '_')

  case "$access_mode" in
    public|private)
      ;;
    unauthenticated|allow_unauthenticated)
      access_mode="public"
      ;;
    authenticated|require_authentication|no_allow_unauthenticated)
      access_mode="private"
      ;;
    *)
      echo "Invalid GCP access_mode. Use public or private."
      exit 1
      ;;
  esac

  if [ -z "$project_id" ] || [ -z "$region" ] || [ -z "$artifact_repository" ] || [ -z "$service_name" ]; then
    echo "Missing GCP parameters"
    echo "Required:"
    echo "  project_id"
    echo "  region"
    echo "  artifact_repository"
    echo "  service_name"
    exit 1
  fi

  # Artifact Registry image name constraints.
  service_name=$(echo "$service_name" \
    | tr '[:upper:]' '[:lower:]' \
    | sed 's/[^a-z0-9-]/-/g' \
    | sed 's/--*/-/g' \
    | sed 's/^-//' \
    | sed 's/-$//' \
    | cut -c1-63)

  if [ -z "$service_name" ]; then
    service_name="dcf-service"
  fi

  image_ref="${region}-docker.pkg.dev/${project_id}/${artifact_repository}/${service_name}:latest"
  rollout_timeout_seconds="${rollout_timeout_seconds:-420}"
  configure_gcp_wif_auth
  echo "Setting active project: $project_id"
  gcloud config set project "$project_id" >/dev/null

  echo "Building and pushing image via Cloud Build..."
  echo "Image: $image_ref"
  gcloud builds submit "$WORKDIR" --tag "$image_ref" --project "$project_id"

  echo "Artifact Registry image published"

  if [ "$runtime_target" = "cloud_run" ]; then
    if [ -z "$service_name" ]; then
      echo "Missing GCP Cloud Run parameters"
      echo "Required:"
      echo "  service_name"
      exit 1
    fi

    auth_flag="--no-allow-unauthenticated"
    if [ "$access_mode" = "public" ]; then
      auth_flag="--allow-unauthenticated"
    fi

    echo "Deploying image to Cloud Run service..."
    echo "Service: $service_name"
    echo "Region: $region"
    echo "Access mode: $access_mode"

    gcloud run deploy "$service_name" \
      --image "$image_ref" \
      --region "$region" \
      --project "$project_id" \
      --platform managed \
      "$auth_flag" \
      --quiet

    endpoint=$(gcloud run services describe "$service_name" \
      --region "$region" \
      --project "$project_id" \
      --format='value(status.url)')

    echo "Cloud Run deployment completed"
    echo "DCF_IMAGE_REF=$image_ref"
    echo "DCF_CONFIGURED_IMAGE=$image_ref"
    echo "DCF_RUNTIME_TARGET=cloud_run"
    echo "DCF_ACCESS_MODE=$access_mode"
    echo "DCF_PROJECT_ID=$project_id"
    echo "DCF_REGION=$region"
    echo "DCF_SERVICE_NAME=$service_name"
    if [ -n "$endpoint" ]; then
      echo "DCF_ENDPOINT=$endpoint"
    fi
    return
  fi

  if [ "$runtime_target" = "gke" ]; then
    if [ -z "$namespace" ] || [ -z "$deployment_name" ] || [ -z "$container_name" ]; then
      echo "Missing GCP GKE parameters"
      echo "Required:"
      echo "  namespace"
      echo "  deployment_name"
      echo "  container_name"
      exit 1
    fi

    echo "Rolling image out to GKE workload..."
    echo "Namespace: $namespace"
    echo "Deployment: $deployment_name"
    echo "Container: $container_name"
    echo "Access mode: $access_mode"
    echo "GKE access mode is recorded only; ingress/auth policy must be managed by the customer runtime."

    kubectl -n "$namespace" set image "deployment/$deployment_name" "$container_name=$image_ref"
    kubectl -n "$namespace" rollout status "deployment/$deployment_name" --timeout="${rollout_timeout_seconds}s"

    echo "GKE rollout completed"
    echo "DCF_IMAGE_REF=$image_ref"
    echo "DCF_CONFIGURED_IMAGE=$image_ref"
    echo "DCF_RUNTIME_TARGET=gke"
    echo "DCF_ACCESS_MODE=$access_mode"
    echo "DCF_PROJECT_ID=$project_id"
    echo "DCF_REGION=$region"
    echo "DCF_SERVICE_NAME=$service_name"
    echo "DCF_NAMESPACE=$namespace"
    echo "DCF_DEPLOYMENT_NAME=$deployment_name"
    echo "DCF_CONTAINER_NAME=$container_name"
    return
  fi

  echo "Invalid GCP runtime_target. Use cloud_run or gke."
  exit 1
}

########################################
# Switch
########################################
if [ "$CLOUD" == "aws" ]; then
  deploy_aws
elif [ "$CLOUD" == "azure" ]; then
  deploy_azure
elif [ "$CLOUD" == "gcp" ]; then
  deploy_gcp
else
  echo "Invalid cloud. Use aws, azure, or gcp"
  exit 1
fi
