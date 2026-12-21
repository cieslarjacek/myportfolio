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
| `make ci-linting`, `make ci-unit-tests`, `make ci-coverage` | Run the R checks in the `ci` image. |
| `make ci-sast` | Scans `myportfolio-dev` with Trivy. |
| `make ci-sbom` | Writes the CycloneDX SBOM of `myportfolio-dev` to `sbom.cdx.json` (git-ignored); CD attests this file. |
| `make ci-pipeline-lint` | Lints workflows (actionlint, zizmor), the `Dockerfile` (hadolint) and `scripts/*.sh` (ShellCheck). |
| `make ci-checks-only` | All of the checks above, on the images already built. |
| `make ci-all` | Builds both images, then runs `ci-checks-only`. |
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
4. Cache exports use `ignore-error=true`: a failed export (for example
   with the read-only token of a Dependabot pull request) only makes the
   next build slower.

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

## CI pipeline (`ci.yaml`)

Runs on pull requests into `develop` and `release/X.X.X`.

### Branch rules

| Source branch | Target | Jobs | Version format |
|---|---|---|---|
| `feature/*`, `dependabot/*` | `develop` | all | `X.X.X.XXXX` |
| `release/*` | `develop` | "Check pull request" only | `X.X.X` |
| `bugfix/*`, `hotfix/*` | `release/X.X.X` | all | `X.X.X` |

CI pushes no image; CD builds the image after the merge.

Any other source branch fails "Check pull request". The version check is
`scripts/check-version.sh <development|release> <version>`.

### Jobs

1. **Check pull request**: branch rule, version format, TruffleHog secret
   scan of the pull request's commits.
2. Then in parallel:
   1. **Build and scan image**: the composite action
      `.github/actions/build-and-scan` (warm build, Trivy, one cold rebuild
      on fixable findings, final scan). Logs: artifact `sast-log`.
   2. **Run R checks**: builds the `ci` target, then `make ci-linting`,
      `make ci-unit-tests` and `make ci-coverage`. Each check runs even if
      an earlier one failed. Logs: artifact `r-checks-log`.
   3. **Lint pipeline**: `make ci-pipeline-lint`.

The unit-test gate (`ci/unittests.R`) runs the whole testthat suite with
`NOT_CRAN=true`, so snapshot tests run too. It fails on any failed test or
error, and when no test ran.

When a job or step is renamed, update the required status checks of the
branch protection rules (Settings, Branches) to the new names.

### Reading a run

1. Step list: in "Build and scan image", "Scan image (warm)" always shows
   success (`continue-on-error`). "Decide on a cold rebuild" showing success
   instead of skipped means the warm scan found fixable issues and the cold
   path ran.
2. `gh run view <run> --log` can return no usable text. Read one job's log
   through the API instead:

   ```bash
   repo=cieslarjacek/myportfolio
   # Job ID of the job, then its plain-text log.
   job=$(gh run view <run> --repo "$repo" --json jobs \
     --jq '.jobs[] | select(.name == "Check pull request") | .databaseId')
   gh api "repos/${repo}/actions/jobs/${job}/logs" | less
   ```

3. Download an artifact: `gh run download <run> --repo "$repo" -n sast-log`.

### Dependabot

1. `github-actions` (grouped) and `docker` (base image digest; patch
   updates only) run weekly, with a 7-day cooldown after each release.
2. Dependabot pull requests run every check. Their token is read-only, so
   the registry cache export is skipped (`ignore-error=true`).

### Bump TruffleHog

The action's scanner image defaults to `latest`, so the step pins it with
`version: <X.Y.Z>@sha256:<digest>`. Dependabot bumps only the action SHA:
ship each bump from a `feature/*` branch with both the action pin and the
`version:` value, then close the Dependabot pull request as superseded.
Apply a Dependabot pull request's pin lines to a fresh branch with
`gh pr diff <n> --repo <repo> | git apply`.

```bash
V=<X.Y.Z>
# 1. The pinned SHA must equal the commit of the release tag.
git ls-remote https://github.com/trufflesecurity/trufflehog \
  "refs/tags/v${V}" "refs/tags/v${V}^{}" | tail -n 1
# 2. Index digest of the matching scanner image.
docker buildx imagetools inspect "ghcr.io/trufflesecurity/trufflehog:${V}" | grep -m1 '^Digest:'
# 3. The digest really is that scanner version (expect: trufflehog X.Y.Z).
docker run --rm "ghcr.io/trufflesecurity/trufflehog:${V}@sha256:<digest>" --version
```

In the pull request's CI log, "Scan for committed secrets" must pull the
new digest and print `"trufflehog_version": "X.Y.Z"`.

### Refresh a pinned tool image

The pipeline linters (`ACTIONLINT_IMAGE`, `ZIZMOR_IMAGE`, `HADOLINT_IMAGE`,
`SHELLCHECK_IMAGE` in the `Makefile`) are pinned by digest:

```bash
# Index digest of the new tag (here hadolint 2.17.0), then a smoke test.
docker buildx imagetools inspect hadolint/hadolint:v2.17.0 | awk '/^Digest:/ {print $2; exit}'
docker run --rm "hadolint/hadolint:v2.17.0@sha256:<digest>" hadolint --version
```

Update the pin, run `make ci-pipeline-lint`, and fix or explain any new
finding in the same change. zizmor's settings are in `.github/zizmor.yml`.

## CD pipeline (`cd.yaml`, `cd-deploy.yaml`)

The image is built once, on the merge, and every deploy checks that it is
that image before it runs it.

### Triggers

| Event | Version format | What runs |
|---|---|---|
| Push to `develop` | `X.X.X.XXXX` or `X.X.X` | build, scan, push, attest `myportfolio-dev`; deploy DEV |
| Push to `release/**` | `X.X.X` | build, scan, push, attest `myportfolio-test`; deploy TEST |
| Manual, `dev` (on `develop` only) | as above | verify and redeploy `myportfolio-dev:<version>`; no build |
| Manual, `test` | `X.X.X` | verify and redeploy `myportfolio-test:<version>`; no build |
| Manual, `prod` | `X.X.X` | verify `myportfolio-test:<version>`, copy it to `myportfolio-prod:<version>`, deploy PROD |

`<version>` is the `Version:` in `DESCRIPTION` on the ref the run starts
from. A manual run therefore deploys the image that the last merge of that
version built.

### Jobs

1. **Validate version**: target environment (dispatch input, else the
   branch), and the version format via `scripts/check-version.sh`.
2. **Build, scan and attest image** (pushes only):
   1. The composite action `.github/actions/build-and-scan` (the same Trivy
      gate as CI).
   2. Pushes `:<version>` and `:sha-<commit>`. There is no `:latest`: every
      deploy names a version. Pushing the same version again moves the tag
      to the new digest.
   3. `make ci-sbom`, then `actions/attest` twice on the pushed digest: SLSA
      build provenance, and the CycloneDX SBOM. Both are signed with the
      job's OIDC token (Sigstore) and stored in GHCR next to the image.
3. **Promote TEST image to PROD** (manual `prod` only): verifies the TEST
   image, then `docker buildx imagetools create` copies it to
   `myportfolio-prod:<version>` inside the registry. The digest stays the
   same, so the TEST attestations cover the PROD image; the job fails if the
   digests differ.
4. **Deploy to DEV/TEST/PROD** (`cd-deploy.yaml`): verifies the image's
   attestations with `scripts/verify-image.sh`, then runs the deploy over
   SSH. A failed verification stops the deploy before SSH.

### Attestations

`scripts/verify-image.sh <ghcr.io/owner/name:tag>` resolves the tag to its
digest, checks both attestations with `gh attestation verify`
(`--signer-workflow` pins them to this repository's `cd.yaml`), and prints
the digest. Check an image by hand:

```bash
image=ghcr.io/cieslarjacek/myportfolio-test
digest=$(docker buildx imagetools inspect "$image:<version>" | awk '/^Digest:/ {print $2; exit}')
# Build provenance: which workflow run, commit and ref built this digest.
gh attestation verify "oci://$image@$digest" --repo cieslarjacek/myportfolio \
  --signer-workflow cieslarjacek/myportfolio/.github/workflows/cd.yaml
# SBOM: the attested component list (CycloneDX).
gh attestation verify "oci://$image@$digest" --repo cieslarjacek/myportfolio \
  --predicate-type https://cyclonedx.org/bom --format json \
  --jq '.[0].verificationResult.statement.predicate.components | length'
```

1. Images pushed before build-once CD have no attestations, so a manual
   redeploy of such a version fails at "Verify image attestations". Merge
   a new version (or re-push that version from its branch) to get an
   attested image.
2. Trivy's SBOM lists the Ubuntu packages and other files it recognises;
   it has no analyzer for the installed R library, so R packages are
   not listed. `renv.lock` (attested as part of the source commit) remains
   the record of R package versions.
3. Attestations are not written to GitHub's storage records
   (`create-storage-record: false`): those need an organization-owned
   repository.
