# Multi-stage image for the myportfolio Shiny app.
#
# Stages (one purpose each):
#   base          Runtime system libraries and the unprivileged app user.
#   dependencies  R packages from renv.lock, as P3M Linux binaries.
#   ci            dependencies + lintr, testthat, covr, oysteR.
#   build         Installs the myportfolio package.
#   runtime       base + the installed R library; the image that is deployed.
#
# Build with "make docker-build" (runtime) or "make docker-build-ci" (ci).

############################################
# base: runtime system libraries and app user
############################################
# rocker/r-ver 4.5.3 (Ubuntu 24.04 "noble"), pinned by index digest. Refresh
# procedure: docs/ci-cd.md, "Refresh the base image".
FROM ghcr.io/rocker-org/r-ver:4.5.3@sha256:f5a72ffeea7ed592b2a5990f87101beef8ef3cae0e4ff7327088e80368f0aef9 AS base

# Fixed UID/GID so that files and volumes have a predictable owner on every
# host (the same UID as the myetl image).
ARG APP_UID=10001

# Shared libraries that the R packages' compiled code links against, found with
# "readelf -d" on every "libs/*.so" in the restored library:
#   libgdal34t64, libgeos-c1t64, libproj25  sf, terra
#   libicu74                                 stringi
#   libmysqlclient21                         RMariaDB
#   libpng16-16t64                           png
#   libudunits2-0                            units
#   libuv1t64                                fs
#   libxml2                                  xml2
# curl is used by HEALTHCHECK.
# Not version-pinned: Ubuntu drops superseded versions, so pins break builds.
# hadolint ignore=DL3008
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade --yes --no-install-recommends \
    && DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends \
    curl \
    libgdal34t64 \
    libgeos-c1t64 \
    libicu74 \
    libmysqlclient21 \
    libpng16-16t64 \
    libproj25 \
    libudunits2-0 \
    libuv1t64 \
    libxml2 \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid "${APP_UID}" app \
    && useradd --uid "${APP_UID}" --gid app --create-home --shell /usr/sbin/nologin app

############################################
# dependencies: R packages from renv.lock
############################################
FROM base AS dependencies

# P3M serves Linux binaries for noble, so no package is compiled. It overrides
# the lockfile's CRAN URL; archived versions are served from the same URL.
ENV RENV_CONFIG_REPOS_OVERRIDE=https://p3m.dev/cran/__linux__/noble/latest
# The renv cache lives in a BuildKit cache mount that disappears after the RUN,
# so packages are copied into the library, never symlinked.
ENV RENV_PATHS_CACHE=/var/cache/renv
ENV RENV_CONFIG_CACHE_SYMLINKS=FALSE
# renv's system-requirements check lists "-dev" build packages, which binaries
# do not need; the load check in the runtime stage tests the real libraries.
ENV RENV_CONFIG_SYSREQS_CHECK=FALSE

WORKDIR /build
COPY renv.lock renv.lock

# 1. Bootstrap renv from the base image's dated P3M snapshot (fixed by the base
#    digest).
# 2. Restore renv.lock (including its own renv version) into the site library,
#    which the runtime stage copies.
RUN --mount=type=cache,target=/var/cache/renv \
    Rscript -e "install.packages('renv')" \
    && Rscript -e "renv::restore(lockfile = 'renv.lock', library = .libPaths()[1], prompt = FALSE)"

############################################
# ci: R check tooling (lint, tests, coverage)
############################################
FROM dependencies AS ci

# Tool versions live in ci/r_packages.R; changing the app code does not
# rebuild this stage. The package source is mounted at /app by
# docker-compose.yaml (service "ci").
COPY ci/r_packages.R /build/r_packages.R
RUN --mount=type=cache,target=/var/cache/renv \
    Rscript /build/r_packages.R

WORKDIR /app

############################################
# build: install the myportfolio package
############################################
FROM dependencies AS build

COPY DESCRIPTION NAMESPACE /build/myportfolio/
COPY R/ /build/myportfolio/R/
COPY man/ /build/myportfolio/man/
COPY inst/ /build/myportfolio/inst/
RUN R CMD INSTALL /build/myportfolio

############################################
# runtime: the deployed image
############################################
FROM base AS runtime

# Only the R library: no compiler toolchain beyond the base image's, no
# package sources, no renv cache.
COPY --from=build /usr/local/lib/R/site-library /usr/local/lib/R/site-library

# Fail the build if any package cannot load (e.g. a missing system library).
# SessionLogger writes "logs/" relative to the app directory, which runApp()
# makes the working directory; it is the only writable path the app needs.
RUN Rscript -e "invisible(lapply(rownames(installed.packages(lib.loc = .libPaths()[1])), loadNamespace))" \
    && install --directory --owner=app --group=app \
    "$(Rscript -e "cat(system.file('shiny', package = 'myportfolio'))")/logs"

# Numeric UID:GID, so that the runtime can check for a non-root user without
# reading the image's /etc/passwd (hadolint DL3066).
ARG APP_UID
USER ${APP_UID}:${APP_UID}
WORKDIR /home/app
EXPOSE 3838

# SIGINT lets shiny::runApp() stop cleanly, so shiny::onStop() callbacks run
# (the session log is uploaded to storage) before the container exits.
STOPSIGNAL SIGINT

# The app needs Vault, the database and storage to start, so allow 60 s.
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD ["curl", "--fail", "--silent", "--output", "/dev/null", "http://127.0.0.1:3838/"]

CMD ["Rscript", "-e", "shiny::runApp(appDir = system.file('shiny', package = 'myportfolio'), host = '0.0.0.0', port = 3838)"]

# Per-build metadata, declared after the last RUN so that it cannot invalidate
# a cached layer. "org.opencontainers.image.version" is checked by the PROD
# promotion in "cd-deploy.yaml".
ARG APP_VERSION
ARG GIT_COMMIT
LABEL org.opencontainers.image.title="myportfolio" \
    org.opencontainers.image.description="My Portfolio Shiny app." \
    org.opencontainers.image.source="https://github.com/cieslarjacek/myportfolio" \
    org.opencontainers.image.licenses="MIT" \
    org.opencontainers.image.version="${APP_VERSION}" \
    org.opencontainers.image.revision="${GIT_COMMIT}"
