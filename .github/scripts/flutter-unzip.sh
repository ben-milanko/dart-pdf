# Sourced via BASH_ENV only during Flutter setup. Git for Windows no longer
# bundles unzip on windows-latest (subosito/flutter-action#408).
if [[ $RUNNER_OS == Windows ]] && ! command -v unzip >/dev/null; then
  # Support flutter-action's SDK extraction command using the runner's 7-Zip.
  unzip() {
    if [[ $# != 5 || $1 != -q || $2 != -o || $4 != -d ]]; then
      echo 'Unexpected unzip arguments from flutter-action' >&2
      return 1
    fi
    7z x -y -bso0 "$3" "-o$5"
  }
fi
