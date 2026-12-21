message("Running COVERAGE check...")
package_coverage <- covr::package_coverage()
actual_coverage <- covr::percent_coverage(package_coverage)
expected_coverage <- 80

print(package_coverage)
Sys.sleep(1)
if (actual_coverage < expected_coverage) {
  message("Coverage BELOW threshold: ", expected_coverage, "%")
  quit(status = 1)
}
message("Coverage ABOVE threshold: ", expected_coverage, "%")
