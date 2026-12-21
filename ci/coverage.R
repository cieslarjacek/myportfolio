message("Running COVERAGE check...")
test_results <- covr::package_coverage()
actual_coverage <- covr::percent_coverage(test_results)
expected_coverage <- 80

print(test_results)
Sys.sleep(1)
if (actual_coverage < expected_coverage) {
  message("Coverage BELOW threshold: ", expected_coverage, "%")
  quit(status = 1)
}
message("Coverage ABOVE threshold: ", expected_coverage, "%")
