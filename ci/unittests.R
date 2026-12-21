# Run the package's testthat suite against the mounted source and fail the
# CI job on any failure or error, or when no test ran at all.
message("Running UNIT TESTS check...")

# Snapshot tests (expect_snapshot) skip on CRAN; this gate runs them.
Sys.setenv(NOT_CRAN = "true")

# test_local() loads the package from source with pkgload, so the CI image
# needs no installed copy. stop_on_failure = FALSE lets the summary below
# report every failing test before the script exits.
test_results <- as.data.frame(
  testthat::test_local(
    ".",
    reporter = testthat::ProgressReporter$new(show_praise = FALSE),
    stop_on_failure = FALSE
  )
)

test_count <- nrow(test_results)
issue_count <- sum(test_results$failed) + sum(test_results$error)

message("Number of tests run: ", test_count)
print(test_results)
Sys.sleep(1)
message("Number of issues found: ", issue_count)
if (test_count == 0 || issue_count > 0) {
  quit(status = 1)
}
