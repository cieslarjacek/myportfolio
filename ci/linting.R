message("Running LINT check...")
# The CI image does not install the package, so load it from the
# mounted source first.
pkgload::load_all(quiet = TRUE)
test_results <- lintr::lint_package()
issue_count <- length(test_results)

print(test_results)
Sys.sleep(1)
message("Number of issues found: ", issue_count)
if (issue_count > 0) {
  quit(status = 1)
}
