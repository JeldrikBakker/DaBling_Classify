#!/bin/bash
# scripts/setup_container.sh -- prepare a fresh Ubuntu 24.04 container for the Classification Workbench (task 16, reviewer
# decision 5 after the environment loss of 2026-11-24). Idempotent: every step is skipped when its result is already there.
#   R 4.6.1 (CRAN apt, held; the version of every gate since task 08b) with the reference BLAS / LAPACK, Quarto 1.5.57,
#   the renv library from Posit Package Manager binaries, the raw data (SHA-256 checked), the unit tables, the per-class counts.
# Run as root, from any folder:  bash <checkout>/scripts/setup_container.sh
# The cloud environment's setup script calls this file. Check afterwards (docs/validation_reference_machine.md, item 0):
#   LC_ALL=C.UTF-8 Rscript scripts/11_regression_gate.R --gate quick     ->  GATE PASSED: 48 checks, 0 failed
set -e
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DEBIAN_FRONTEND=noninteractive

if ! R --version 2>/dev/null | grep -q "R version 4.6.1"; then
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends wget ca-certificates gnupg
  wget -qO /etc/apt/trusted.gpg.d/cran_ubuntu_key.asc https://cloud.r-project.org/bin/linux/ubuntu/marutter_pubkey.asc
  echo "deb https://cloud.r-project.org/bin/linux/ubuntu noble-cran40/" > /etc/apt/sources.list.d/cran.list
  apt-get update -qq
  V=4.6.1-9.2404.0
  apt-get install -y -qq --no-install-recommends r-base-core=$V r-base-dev=$V r-recommended=$V \
    libcurl4-openssl-dev libssl-dev libxml2-dev libfontconfig1-dev libharfbuzz-dev libfribidi-dev libfreetype6-dev \
    libpng-dev libtiff5-dev libjpeg-dev libgit2-dev libuv1-dev cmake pandoc locales libopenblas0-pthread \
    libsecret-1-0 libsodium23 libglpk40 libudunits2-0 libzmq5 libicu74
  apt-mark hold r-base-core r-base-dev r-recommended
fi

# the reference BLAS / LAPACK: the PPM binary of `float` needs OpenBLAS, and installing it switches R's BLAS
update-alternatives --set libblas.so.3-x86_64-linux-gnu /usr/lib/x86_64-linux-gnu/blas/libblas.so.3
update-alternatives --set liblapack.so.3-x86_64-linux-gnu /usr/lib/x86_64-linux-gnu/lapack/liblapack.so.3

if ! command -v quarto >/dev/null; then
  wget -qO /tmp/quarto.deb https://github.com/quarto-dev/quarto-cli/releases/download/v1.5.57/quarto-1.5.57-linux-amd64.deb
  dpkg -i /tmp/quarto.deb >/dev/null && rm -f /tmp/quarto.deb
fi

cd "$REPO"
export LC_ALL=C.UTF-8 RENV_CONFIG_PPM_ENABLED=TRUE
export RENV_CONFIG_REPOS_OVERRIDE="https://packagemanager.posit.co/cran/__linux__/noble/latest"
# png: the lockfile spells its version 0.1.9, the repository 0.1-9 (the same version), so it is installed on its own
Rscript -e 'if (!requireNamespace("png", quietly = TRUE)) renv::install("png@0.1-9", prompt = FALSE); renv::restore(prompt = FALSE, exclude = "png")'
Rscript --vanilla scripts/00_fetch_data.R
for c in norway_nace esco_isco; do
  [ -f "data/processed/$c/units/manifest.json" ] || Rscript scripts/01b_units.R --config "config/$c.yml"
done
Rscript scripts/09_perf_precompute.R --class-counts
echo "setup done: R $(Rscript -e 'cat(as.character(getRversion()))'), quarto $(quarto --version)"
