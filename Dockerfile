ARG PYTHON_IMAGE=python:3.12-slim

FROM ${PYTHON_IMAGE}
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    git \
    awscli \
    unzip \
    build-essential \
    pkg-config \
    python3-dev \
    libfreetype6-dev \
    libpng-dev \
    curl \
    ca-certificates \
    gnupg \
    && rm -rf /var/lib/apt/lists/*

# Install Node.js (required for OSC CLI). Pinned to the 24.x line (not setup_lts.x)
# for CVE-2026-111497; the build fails below the fixed release 24.22.1.
RUN curl -fsSL https://deb.nodesource.com/setup_24.x | bash - \
    && apt-get install -y nodejs \
    && node -e 'const [M,m,p]=process.versions.node.split(".").map(Number); if (M!==24||m<22||(m===22&&p<1)) { console.error("Node "+process.versions.node+" is below 24.22.1 (CVE-2026-111497)"); process.exit(1) }' \
    && node --version \
    && rm -rf /var/lib/apt/lists/*

RUN pip install gradio

# Version of @osaas/cli that is installed into the image below and run by
# docker-entrypoint.sh. This is the single place the version is pinned; bump it
# here. Installing at build time keeps the config load off the npm registry,
# which a container start would otherwise hit with a cold cache every time.
# The npm cache is removed in the same layer: it holds files the image secret
# scan rejects.
ENV OSAAS_CLI_VERSION=4.35.0
RUN npm install --global --prefix /usr/local --omit=dev --no-audit --no-fund "@osaas/cli@${OSAAS_CLI_VERSION}" \
    && test -x /usr/local/bin/osc \
    && npm cache clean --force \
    && rm -rf /root/.npm
WORKDIR /runner
COPY ./scripts ./
RUN chmod +x ./*.sh
VOLUME /usercontent
ENV PORT=8080
ENTRYPOINT [ "/runner/docker-entrypoint.sh" ]
CMD [ "auto" ]
