# 1) Build stage: fetch deps and prepare code
FROM dart:3.13.5@sha256:7efb22ee3003e3aaa7af34840bfacb2fc1b06e1ac1295237dfcca1552816588e AS build


# Native amd64 build: exact cloud CLI package pins from registered vendor sources.
# Dart's reviewed Debian trixie base supplies AWS CLI 2. Microsoft documents
# bookworm as its Debian fallback repository when a newer distribution is absent.
# Fresh signed-APT install and provider/runtime acceptance remain release gates.
# Install CA certs only if not already present.
# If your app calls any external HTTPS APIs (e.g. Pub/Sub, other HTTP services)
# The cluster’s ingress (or GCP Load Balancer) handles incoming SSL connections

RUN apt-get update && \
  apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    wget \
    unzip \
    zip \
    gnupg \
    lsb-release \
    awscli=2.23.6-1 && \
  mkdir -p /etc/apt/keyrings && \
  curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg \
    | gpg --dearmor -o /etc/apt/keyrings/google-cloud.gpg && \
  echo "deb [signed-by=/etc/apt/keyrings/google-cloud.gpg] https://packages.cloud.google.com/apt cloud-sdk main" \
    > /etc/apt/sources.list.d/google-cloud-sdk.list && \
  apt-get update && \
  apt-get install -y --no-install-recommends google-cloud-cli=587.0.0-0 && \
  curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
    | gpg --dearmor -o /etc/apt/keyrings/microsoft.gpg && \
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/azure-cli/ bookworm main" \
    > /etc/apt/sources.list.d/azure-cli.list && \
  apt-get update && \
  apt-get install -y --no-install-recommends azure-cli=2.90.0-1~bookworm && \
  rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY pubspec.* ./
COPY api/      ./api/
COPY core/     ./core/
COPY infrastructure/ ./infrastructure/
COPY functions/ ./functions/
# for testing firebase auth SDK in relative path
#COPY ./firebase-dart-admin-auth-sdk/ ./firebase-dart-admin-auth-sdk/


# Install OnePub and fetch all deps
RUN dart pub global activate onepub 7.0.0

# Authentication is available only to this dependency-fetch instruction.
# OnePub and Dart token stores are temporary mounts, never image layers.
RUN --mount=type=secret,id=onepub_token,required=true \
    --mount=type=tmpfs,target=/root/.onepub \
    --mount=type=tmpfs,target=/root/.config \
    export ONEPUB_TOKEN="$(cat /run/secrets/onepub_token)" && \
    onepub import > /dev/null && \
    dart pub get

# Re-copy everything and lock deps for offline
COPY . .
RUN dart pub get --offline
RUN chmod +x /app/functions/deploy.sh && ln -sf /app/functions/deploy.sh /app/deploy.sh

# Bin path is different so we need to create a bin folder
RUN mkdir -p bin
RUN find . -name "*.dart" -exec grep -H "mirrors" {} \; || echo "No mirrors found in project files"
RUN grep -r "dart:mirrors" /root/.pub-cache/hosted/pub.dartlang.org || echo "No mirrors found"
# RUN dart compile exe api/bin/server.dart -o bin/server

# Build minimal serving image from AOT-compiled `/server` and required system
# libraries and configuration files stored in `/runtime/` from the build stage.
# FROM dart:stable AS runtime
# FROM scratch
#COPY --from=build /build/ /
#COPY --from=build /app/bin/server /app/bin/

# Start server.
EXPOSE 8080
# CMD ["/app/bin/server"]
# RUN find /app -maxdepth 4 -type f
CMD ["dart", "run", "api/bin/server.dart"]
