#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/.build/format/bin:$PWD/.build/blood-tool:$PATH"
native=(native/*.[hm] Sources/CSMC/*.c Sources/CSMC/include/*.h Tests/*.c)
if [[ ${1:-} == --write ]]; then
  clang-format -i "${native[@]}"
  shfmt -i 2 -ci -w tools/*.sh
  ruff check --fix tools tests-release
  ruff format tools tests-release
  (cd app && blood lint --fix)
fi
clang-format --dry-run -Werror "${native[@]}"
shfmt -i 2 -ci -d tools/*.sh
shellcheck tools/*.sh
ruff check tools tests-release
ruff format --check tools tests-release
(cd app && blood check && blood lint)
