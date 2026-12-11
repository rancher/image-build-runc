ARG GO_IMAGE=rancher/hardened-build-base:v1.26.12b2
FROM ${GO_IMAGE} AS builder
# setup required packages
RUN set -x && \
    apk --no-cache add \
    file \
    gcc \
    git \
    libselinux-dev \
    libseccomp-dev \
    libseccomp-static \
    make
# Starting with runc v1.5, libpathrs is required. Since libpathrs is not available in the stable Alpine repositories, 
# we need to use the edge community repository to install it.
RUN set -x && \
    apk add --no-cache \
    --repository=https://dl-cdn.alpinelinux.org/alpine/edge/community \
    libpathrs-dev
# setup the build
ARG PKG="github.com/opencontainers/runc"
ARG TAG
ARG TARGETARCH
RUN git clone --depth=1 https://${PKG}.git $GOPATH/src/${PKG}
WORKDIR $GOPATH/src/${PKG}
RUN git fetch --all --tags --prune
RUN git checkout tags/${TAG} -b ${TAG}
COPY go-mod-overrides ./go-mod-overrides
RUN go-mod-replacer -local ./go-mod-overrides
# Remove this version check once all supported runc versions are greater than v1.6.0.
RUN set -e; \
    case "${TAG}" in \
        v1.6.0-*) goexperiment=boringcrypto ;; \
        *) if [ "$(printf '%s\n' v1.6.0 "${TAG}" | sort -V | head -n 1)" = "v1.6.0" ]; then \
            goexperiment=; \
        else \
            goexperiment=boringcrypto; \
        fi ;; \
    esac; \
    BUILDTAGS='seccomp selinux apparmor' GOEXPERIMENT="${goexperiment}" make static; \
    go-assert-static.sh runc; \
    if [ "${TARGETARCH}" = "amd64" ] && [ "${goexperiment}" = "boringcrypto" ]; then \
        go-assert-boring.sh runc; \
    fi
RUN install -s runc /usr/local/bin
RUN runc --version

FROM scratch
LABEL org.opencontainers.image.url="https://hub.docker.com/r/rancher/hardened-runc"
LABEL org.opencontainers.image.source="https://github.com/rancher/image-build-runc"
COPY --from=builder /usr/local/bin/ /usr/local/bin/
