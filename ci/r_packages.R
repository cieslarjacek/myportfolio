# Install the R check tooling at exact versions into the CI image.
#
# Runs in the "ci" stage of the Dockerfile, after renv.lock is restored. The
# packages come from the P3M repository set in RENV_CONFIG_REPOS_OVERRIDE, as
# Linux binaries. Their own dependencies are resolved at build time.
#
# pkgload lets lintr's object_usage_linter (and testthat) load the package
# source mounted at /app; the CI image does not install the package itself.
ci_package_versions <- c(
  covr = "3.6.5",
  lintr = "3.3.0-1",
  oysteR = "0.1.4",
  pkgload = "1.5.3",
  testthat = "3.3.2"
)

renv::install(
  sprintf("%s@%s", names(ci_package_versions), ci_package_versions),
  library = .libPaths()[1],
  prompt = FALSE
)
