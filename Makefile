SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

# GENERAL SETUP
## Always make sure that the correct environment is set up.
ENV_NAME := dev
ENV_FILE := $(ENV_NAME).env
ENV_VALUE = scripts/env-value.sh $(ENV_FILE)

APP_MAIN_DIR := /app
APP_NAME := $(shell grep '^Package:' DESCRIPTION | cut -d ' ' -f2)
APP_VERSION := $(shell grep '^Version:' DESCRIPTION | cut -d ' ' -f2)
GIT_COMMIT := $(shell git rev-parse HEAD)

# DOCKER BUILD SETUP
IMAGE_NAME := $(APP_NAME)-$(ENV_NAME)
CI_IMAGE_NAME := $(APP_NAME)-ci
DOCKERFILE := Dockerfile
BUILD_LOGFILE := docker_build.log
REBUILD_LOGFILE := docker_rebuild.log

.PHONY: docker-build docker-build-ci docker-rebuild

ifdef CI
  DOCKER_COMMAND := docker
else
  DOCKER_COMMAND := sudo -E docker
endif

## Locally the cache flags are empty, so builds use the local BuildKit cache.
## In CI each target reads and writes its own shared GHCR cache; one ref per
## target, because a cache export replaces the previous one at the same ref.
ifdef CI
  GHCR_CACHE_IMAGE := \
  	ghcr.io/$(shell echo $$GITHUB_REPOSITORY)/$(IMAGE_NAME):buildcache
  GHCR_CI_CACHE_IMAGE := $(GHCR_CACHE_IMAGE)-ci
  BUILDX_CACHE_FROM := --cache-from type=registry,ref=$(GHCR_CACHE_IMAGE)
  BUILDX_CACHE_TO := --cache-to type=registry,ref=$(GHCR_CACHE_IMAGE),mode=max
  BUILDX_CI_CACHE_FROM := $(BUILDX_CACHE_FROM) \
  	--cache-from type=registry,ref=$(GHCR_CI_CACHE_IMAGE)
  BUILDX_CI_CACHE_TO := --cache-to type=registry,ref=$(GHCR_CI_CACHE_IMAGE),mode=max
else
  BUILDX_CACHE_FROM :=
  BUILDX_CACHE_TO :=
  BUILDX_CI_CACHE_FROM :=
  BUILDX_CI_CACHE_TO :=
endif

BUILD_ARGS := \
	--build-arg APP_VERSION=$(APP_VERSION) \
	--build-arg GIT_COMMIT=$(GIT_COMMIT)

## Export variables for docker-compose.
export APP_MAIN_DIR
export CI_IMAGE_NAME
export ENV_FILE
export IMAGE_NAME

# DOCKER BUILD
## Production image (warm): target "runtime".
## Reuses cached layers - reads the cache, writes it back.
docker-build:
	@echo "Building Docker image $(IMAGE_NAME)..."
	@echo "Logs: $(BUILD_LOGFILE)"
	$(DOCKER_COMMAND) buildx build \
		--progress=plain \
		--target runtime \
		$(BUILDX_CACHE_FROM) \
		$(BUILDX_CACHE_TO) \
		$(BUILD_ARGS) \
		--file $(DOCKERFILE) \
		--tag $(IMAGE_NAME) \
		--load \
		. \
		2>&1 | tee $(BUILD_LOGFILE)

## CI image: target "ci".
## Shares the base and dependencies layers with the production image.
docker-build-ci:
	@echo "Building CI Docker image $(CI_IMAGE_NAME)..."
	@echo "Logs: $(BUILD_LOGFILE)"
	$(DOCKER_COMMAND) buildx build \
		--progress=plain \
		--target ci \
		$(BUILDX_CI_CACHE_FROM) \
		$(BUILDX_CI_CACHE_TO) \
		--file $(DOCKERFILE) \
		--tag $(CI_IMAGE_NAME) \
		--load \
		. \
		2>&1 | tee -a $(BUILD_LOGFILE)

## Production image (cold): target "runtime".
## No cached layers - never reads it, writes it back.
docker-rebuild:
	@echo "Rebuilding Docker image $(IMAGE_NAME) with no cache..."
	@echo "Logs: $(REBUILD_LOGFILE)"
	$(DOCKER_COMMAND) buildx build \
		--no-cache \
		--pull \
		--progress=plain \
		--target runtime \
		$(BUILDX_CACHE_TO) \
		$(BUILD_ARGS) \
		--file $(DOCKERFILE) \
		--tag $(IMAGE_NAME) \
		--load \
		. \
		2>&1 | tee $(REBUILD_LOGFILE)

# LOCAL CI PIPELINE
.PHONY: ci-all ci-only-checks

ci-all: docker-build docker-build-ci ci-linting ci-sast ci-coverage ci-unit-tests ci-integration-tests
ci-checks-only: ci-linting ci-sast ci-coverage ci-unit-tests ci-integration-tests

ci-linting:
	$(DOCKER_COMMAND) compose --profile ci run --rm ci \
		Rscript $(APP_MAIN_DIR)/ci/linting.R \
		2>&1 | tee ci_linting.log

## Refresh the pin by digest - never pull `latest`.
## Refresh procedure: docs/ci-cd.md, "Refresh the Trivy image".
TRIVY_IMAGE := aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36

## CI pipeline uses "ci_sast_warm.log" and "ci_sast_cold.log".
SAST_LOGFILE ?= ci_sast.log

ci-sast:
	@echo "Running SAST check..." | tee $(SAST_LOGFILE)
	@echo "Container image scan (Trivy)..." | tee -a $(SAST_LOGFILE)
	$(DOCKER_COMMAND) run --rm \
		-v /var/run/docker.sock:/var/run/docker.sock \
		$(TRIVY_IMAGE) image \
		--exit-code 1 \
		--severity HIGH,CRITICAL \
		--ignore-unfixed \
		--skip-dirs "**/openssl/doc" \
		$(IMAGE_NAME) \
		2>&1 | tee -a $(SAST_LOGFILE)
## TODO: TURN IT ON AFTER oysteR ISSUES WITH SONATYPE MIGRATION ARE RESOLVED.
## https://github.com/sonatype-nexus-community/oysteR/pull/82
##	$(DOCKER_COMMAND) compose --profile ci run --rm ci \
##		Rscript $(APP_MAIN_DIR)/ci/sast.R \
##		2>&1 | tee -a $(SAST_LOGFILE)

ci-coverage:
	$(DOCKER_COMMAND) compose --profile ci run --rm ci \
		Rscript $(APP_MAIN_DIR)/ci/coverage.R \
		2>&1 | tee ci_coverage.log

ci-unit-tests:
	$(DOCKER_COMMAND) compose --profile ci run --rm ci \
		Rscript $(APP_MAIN_DIR)/ci/unittests.R \
		2>&1 | tee ci_unittests.log

## TODO: ADD IT.
## ci-integration-tests:
## 	$(DOCKER_COMMAND) compose --profile ci run --rm ci \
## 		Rscript -e "testthat::test_dir('tests/integration')"

# DOCKER RUN
.PHONY: run-bash run-r ssh-tunnel-open ssh-tunnel-close run-app 

run-bash:
	$(DOCKER_COMMAND) compose --profile ci run --rm ci /bin/bash

run-r:
	$(DOCKER_COMMAND) compose --profile ci run --rm ci R --no-save --no-restore

## SSH tunnel to the server: Vault, MinIO and the database.
ssh-tunnel-open:
	@scripts/ssh-tunnel.sh open $(ENV_FILE)

ssh-tunnel-close:
	@scripts/ssh-tunnel.sh close $(ENV_FILE)

## IMPORTANT: Run only with "LOCAL_RUN=false" in ".env" file.
## IMPORTANT: Remember to update "VAULT_TOKEN" in ".env" file.
run-app: ssh-tunnel-open
	DB_REMOTE_HOST="$$($(ENV_VALUE) DB_REMOTE_HOST)" \
	$(DOCKER_COMMAND) compose -f docker-compose.yaml -f docker-compose.local.yaml up shiny-app; \
	make ssh-tunnel-close
