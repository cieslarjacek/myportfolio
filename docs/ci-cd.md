# Docker image, CI and CD

How the app image is built and checked, and the procedures to keep it
current. Commands run from the repository root.

## Docker image

### Stages

One `Dockerfile`, five stages, each with one purpose:

| Stage | Built from | Holds | Used by |
|---|---|---|---|
| `base` | `rocker/r-ver` (pinned by digest) | Ubuntu security updates, the shared libraries the R packages link against, `curl` for the health check, user `app` (UID/GID 10001) | every other stage |
| `dependencies` | `base` | R packages from `renv.lock`, installed as Posit Package Manager (P3M) Linux binaries | `ci`, `build` |
| `ci` | `dependencies` | lintr, testthat, covr, oysteR and pkgload at the versions in `ci/r_packages.R` | `make docker-build-ci` |
| `build` | `dependencies` | the installed `myportfolio` package | `runtime` |
| `runtime` | `base` | the R library from `build`; runs as `app` | `make docker-build`, deploys |

1. Only `renv.lock` changes rebuild `dependencies`; app code changes rebuild
   only `build` and the library copy in `runtime`. The `ci` stage never sees
   app code: `docker-compose.yaml` mounts the package source at `/app`.
2. `runtime` loads every installed package during the build, so a missing
   system library fails the build instead of the running app.
3. The app's only writable path is `logs/` inside the installed app
   directory (`SessionLogger` writes there; `shiny::runApp()` makes the app
   directory the working directory).
4. `STOPSIGNAL SIGINT` lets `shiny::runApp()` stop cleanly, so the
   `shiny::onStop()` callback uploads the session log before exit.

### Build and run locally

| Target | What it does |
|---|---|
| `make docker-build` | Builds the `runtime` target as `myportfolio-dev` (warm, uses the layer cache). |
| `make docker-rebuild` | Same, without the cache (cold). |
| `make docker-build-ci` | Builds the `ci` target as `myportfolio-ci`. |
| `make ci-linting`, `make ci-coverage`, `make ci-unit-tests` | Run the R checks in the `ci` image. |
| `make ci-sast` | Scans `myportfolio-dev` with Trivy. |
| `make run-app` | Opens the SSH tunnel and starts the app from `myportfolio-dev` (needs `dev.env` with `LOCAL_RUN=false`). |

Check a fresh image:

```bash
# User, health check and labels of the image.
docker image inspect myportfolio-dev \
  --format '{{.Config.User}} {{json .Config.Healthcheck}} {{json .Config.Labels}}'
# Health state of a running container (starting -> healthy).
docker inspect --format '{{.State.Health.Status}}' <container>
```

### Add an R package

1. Add it to `DESCRIPTION` and record it in `renv.lock` (`renv::install()`,
   then `renv::snapshot()`).
2. Run `make docker-build`. If the load check in `runtime` fails with
   `unable to load shared object ... cannot open shared object file`, list
   the missing libraries in the `dependencies` stage:

   ```bash
   docker buildx build --target dependencies --tag myportfolio-deps --load .
   docker run --rm --entrypoint bash myportfolio-deps -c '
     export LD_LIBRARY_PATH=/usr/local/lib/R/lib  # libR.so, as R sets it
     for so in /usr/local/lib/R/site-library/*/libs/*.so; do
       ldd "$so" | awk -v so="$so" "/not found/ {print \$1, \"needed by\", so}"
     done'
   ```

3. Find the Ubuntu package that ships each missing file (search "noble"
   package contents on <https://packages.ubuntu.com>) and add the runtime
   package, never the `-dev` one, to the `apt-get install` list in `base`,
   with a line in the comment above it.

### Refresh the base image

The base image is pinned by its index digest. To check a new digest:

```bash
# 1. Index digest of the tag on GHCR and on Docker Hub (must match).
for ref in ghcr.io/rocker-org/r-ver docker.io/rocker/r-ver; do
  printf '%-26s %s\n' "$ref" \
    "$(docker buildx imagetools inspect "$ref:4.5.3" | awk '/^Digest:/ {print $2; exit}')"
done
# 2. The pinned image runs the expected R version.
docker run --rm "ghcr.io/rocker-org/r-ver:4.5.3@sha256:<digest>" R --version | head -n 1
```

A new R minor version (for example 4.6) also changes the Ubuntu release,
so the runtime library package names in `base` may change; the load check
shows which.

### Layer cache

1. A changed `--build-arg` invalidates every `RUN` after its `ARG`.
   Per-build values (`APP_VERSION`, `GIT_COMMIT`) are therefore declared
   after the last `RUN` and only set labels.
2. In CI each target reads and writes its own registry cache
   (`:buildcache` for `runtime`, `:buildcache-ci` for `ci`): an export
   replaces the previous cache at the same reference.
3. Diagnose a cache miss: count the `CACHED` steps in the build log
   (`docker_build.log`); the first step that is not cached is the one whose
   input changed.

### Vulnerability scan (Trivy)

1. `make ci-sast` fails on fixable HIGH or CRITICAL findings.
2. In CI a failed warm scan triggers one cold rebuild (`make docker-rebuild`),
   which re-runs `apt-get upgrade` in `base`, then a final scan.
3. A finding that survives the cold rebuild has no fix in Ubuntu's archive
   yet, or comes from an R package: read `ci_sast_cold.log` in the
   `sast-log` artifact (`gh run download <run> -n sast-log`).
4. Trivy is pinned by digest in the `Makefile` (`TRIVY_IMAGE`); refresh it
   with the procedure below.

### Refresh the Trivy image

Never use the `latest` tag, and never take a digest from one registry
alone. In March 2026 attackers used Aqua's own release pipeline to publish
credential-stealing Trivy images under 0.69.4 to 0.69.6 and `latest`
(GHSA-69fq-xp46-6x23, CVE-2026-33634), so a signature from that pipeline
does not prove a clean image either. This matters because `make ci-sast`
mounts the Docker socket, in a CI job that holds a GHCR token.

1. Pick the release on <https://github.com/aquasecurity/trivy/releases> and
   read its notes for flag changes and for the `Total: N (...)` summary
   line, which the CI SAST gate parses. If that line changes, the gate
   fails closed (an error, not a pass).
2. Check that all three registries serve one index digest, and that the
   image reports the expected version:

   ```bash
   V=<version>  # e.g. 0.77.0
   # 1. One index digest on all three registries.
   for ref in docker.io/aquasec/trivy ghcr.io/aquasecurity/trivy public.ecr.aws/aquasecurity/trivy; do
     printf '%-36s %s\n' "$ref" \
       "$(docker buildx imagetools inspect "$ref:$V" | awk '/^Digest:/ {print $2; exit}')"
   done
   # 2. The pinned image reports the expected version.
   DIGEST=$(docker buildx imagetools inspect "aquasec/trivy:$V" | awk '/^Digest:/ {print $2; exit}')
   [ -n "$DIGEST" ] && docker run --rm "aquasec/trivy:$V@$DIGEST" --version
   ```

   Read the `Digest:` line: `--format '{{.Manifest.Digest}}'` printed the
   default `Name:` header on some buildx versions.
3. Set `TRIVY_IMAGE := aquasec/trivy:<version>@<digest>` in the `Makefile`
   and run `make ci-sast` on a fresh `make docker-build`.
4. In the pull request's CI log, check that the scan pulls the new image
   reference and no longer prints "Version ... of Trivy is now available".
