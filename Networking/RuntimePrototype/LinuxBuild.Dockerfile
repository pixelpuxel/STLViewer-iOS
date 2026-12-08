# Build environment only; no component is deployed as a service.
FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    g++ gcc libc6-dev libstdc++6 libgcc-s1 ca-certificates \
    && rm -rf /var/lib/apt/lists/*
