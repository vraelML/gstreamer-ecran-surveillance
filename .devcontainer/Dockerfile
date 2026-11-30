FROM ubuntu:24.04

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential ca-certificates cmake git graphviz pkg-config \
    gstreamer1.0-tools gstreamer1.0-plugins-base-apps gstreamer1.0-x \
    gstreamer1.0-plugins-good gstreamer1.0-plugins-bad gstreamer1.0-plugins-ugly \
    gstreamer1.0-libav libgstreamer1.0-dev xauth xvfb \
    && rm -rf /var/lib/apt/lists/*
