# My R Shiny Portfolio

An interactive personal portfolio built as a production-grade R package with Shiny - showcasing data science, visualization, and analytical projects.

**Live Demo:** [Coming soon - development and deployment in progress.]

![Status](https://img.shields.io/badge/status-work%20in%20progress-orange)
![R](https://img.shields.io/badge/built%20with-R%20Shiny-276DC3?logo=r)

---

## Preview

![Preview](inst/shiny/www/images/preview_main.png)
![Preview](inst/shiny/www/images/preview_trends.png)

---

## About This Project

This portfolio is an interactive R Shiny web application - and a demonstration of skills in itself. Rather than a static website, it is built with the same tools and standards used in real client projects: interactive maps, dynamic charts, database connectivity and a modular UI.

What sets this project apart is its engineering approach. The app is structured as a **proper R package** (`myportfolio`), complete with a `DESCRIPTION` file, Shiny modules, a full `testthat` test suite, CI scripts, and `renv` for reproducible dependency management.

---

## Current Status

**Work in progress.**

| Section                             | Status      |
| ----------------------------------- | ----------- |
| Main Page                           | In progress |
| Examples - Dashboard - World Trends | Done        |
| Examples - Dashboard - Other        | Planned     |
| Examples - CI/CD                    | In progress |
| Examples - ETL                      | Planned     |
| Examples - Python                   | Planned     |

---

## Features (completed)

- Responsive layout built with `bslib`, tailored HTML/CSS and custom JavaScript code.
- Data fetching from MySQL database using `DBI`, `RMariaDB` and `glue`.
- Interactive data visualization samples using `leaflet`, `plotly` and `DT`.
- Dynamic data filtering and aggregation (`data.table`), and UI controls.
- Package structure, custom functions, modules and `R6` classes, and unit tests (`testthat`).
- Reproducible environment (`renv`) and multi stage Docker image build.

## Planned Features

- "Data Summary" and "Data Modeling" examples.
- Utilizing other statistical and visualization tools (e.g. `tidymodels`, `ggplot2`).
- Working CI/CD and ETL pipelines.

---

## Tech Stack

| Tool                  | Purpose                           |
| --------------------- | --------------------------------- |
| R + Shiny             | Core framework                    |
| `data.table`          | Fast data manipulation            |
| `DBI` + `RMariaDB`    | Database connectivity (MariaDB)   |
| `dplyr` / `tidyr`     | Data wrangling                    |
| `DT`                  | Interactive data tables           |
| `future` + `promises` | Async / non-blocking operations   |
| `ggplot2`             | Static visualizations             |
| `glue`                | String interpolation              |
| `jsonlite`            | JSON parsing and serialization    |
| `leaflet`             | Interactive maps                  |
| `magrittr`            | Pipe operators                    |
| `plotly`              | Interactive charts                |
| `sf`                  | Spatial data handling             |
| `shinycssloaders`     | Loading spinners and async UX     |
| `shinyWidgets`        | Enhanced UI components            |
| Python                | Data processing and scripting     |
| SQL                   | Database queries and data storage |

---

## Run Locally

It is not possible to run the app locally without relevant ".env" files.

The Docker image, the checks and the CI/CD pipelines are described in
[docs/ci-cd.md](docs/ci-cd.md). Build the app image with `make docker-build`
and the check image with `make docker-build-ci`.

---

## Project Structure

```
├── DESCRIPTION                        # Package metadata and dependencies
├── NAMESPACE                          # Exported functions (auto-generated)
├── LICENSE / LICENSE.md               # License information
├── Makefile                           # Dev workflow shortcuts (build, run, checks)
├── Dockerfile                         # Multi-stage image: app runtime and CI check targets
├── docker-compose.yaml                # Local app and CI check containers
├── renv.lock                          # Exact dependency snapshot
├── renv/                              # Reproducible R environment
├── myportfolio.Rproj                  # RStudio project file
│
├── R/                                 # Core package source code - functions, modules and classes
│
├── inst/shiny/                        # Shiny application (shipped with package)
│   ├── app.R                          # App entry point
│   ├── global.R                       # Global setup and data loading
│   ├── ui.R                           # Top-level UI definition
│   ├── server.R                       # Top-level server definition
│   ├── components/                    # Page-level UI and server modules
│   │   ├── main/                      # Landing / main page
│   │   ├── dashboard/                 # Dashboard page (charts, maps, summaries)
│   │   ├── cicd/                      # CI/CD showcase page
│   │   └── etl/                       # ETL showcase page
│   └── www/                           # Static assets
│       ├── css/                       # Stylesheets (grid, variables, per-page styles)
│       ├── js/                        # JavaScript (dashboard events)
│       ├── images/                    # UI images and social icons
│       └── lib/leaflet/               # Bundled Leaflet.js library
│
├── man/                               # Auto-generated roxygen2 documentation
│
├── tests/                             # Automated tests
│
├── docs/                              # Developer documentation (Docker image, CI/CD)
│
├── ci/                                # CI check scripts (run in the CI image)
│   ├── r_packages.R                   # Check tooling versions (lintr, testthat, covr, ...)
│   ├── linting.R                      # Code linting (lintr)
│   ├── custom_linters.R               # Security linters used by .lintr
│   ├── coverage.R                     # Code coverage threshold
│   ├── unittests.R                    # Unit tests
│   └── sast.R                         # Dependency vulnerability scan (oysteR, disabled)
│
└── scripts/                           # Utility scripts
    ├── check-version.sh               # Check the version format (CI, CD)
    ├── env-value.sh                   # Read one setting from an env file
    ├── ssh-tunnel.sh                  # Open/close the SSH tunnel for local runs
    └── verify-image.sh                # Verify an image's attestations (CD)
```

---

## Contact

I’m open to freelance opportunities focused on R Shiny applications and end-to-end data dashboard solutions - including design, development, and maintenance.

- **Malt:** [Jacek Cieslar](https://www.malt.com/profile/jacekcieslar)
- **Upwork:** [Jacek Cieslar](https://www.upwork.com/freelancers/~01dcdac8f2ee9cfc3f?mp_source=share)
- **Email:** contact@jacekdev.com
- **LinkedIn:** [Jacek Cieslar](https://www.linkedin.com/in/jacekcieslar-a08063a9/)

---

_This project is a portfolio demonstration and is actively being developed._
