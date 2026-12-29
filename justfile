#!/usr/bin/env -S just --justfile

import "tools/shared.just"

set unstable
set shell := ["bash", "-c"]

# * Defaults ---------------------------------------------------------------------------
_default:
    @just --list --unsorted

# * Clean ------------------------------------------------------------------------------

# find and remove files from `path` with `name`
find_and_clean path name *other_names:
    find {{ path }} \
    -not -path "./.nox/*" \
    -not -path "./.venv/*" \
    \( -name {{ quote(name) }} {{ prepend("-o -name '", append("'", other_names)) }} \) \
    -print -exec  rm -fr {} +

_clean *dirs:
    rm -fr {{ dirs }}

# clean .nox, build, docs, test, backups, cache
[group("clean")]
clean: (_clean ".nox") clean-build clean-docs clean-test clean-cache clean-backups

# clean plus artifacts (keep .venv)
[group("clean")]
clean-all: clean clean-artifacts

# clean build artifacts
[group("clean")]
[group("dist")]
clean-build: (_clean "build/" "dist/" "dist-conda/")

# clean docs artifacts
[group("clean")]
[group("docs")]
clean-docs: (_clean "docs/_build" "README.pdf") (find_and_clean "docs" "generated")

# clean test and coverage artifacts
[group("clean")]
[group("test")]
clean-test: (_clean ".coverage" "htmlcov")

# clean cache files
[group("clean")]
clean-cache: (_clean ".dmypy.json" ".pytype" "tuna-loadtime.log" ".nox/*/tmp" ".nox/.cache") (find_and_clean "." ".*cache")

# clean backup/checkpoint files
[group("clean")]
clean-backups: (find_and_clean "." ".ipynb_checkpoints" "*~")

# clean python artifacts
[group("clean")]
clean-artifacts: (_clean ".numba_cache/*") (find_and_clean "." "__pycache__") (find_and_clean "." "*.pyd" "*.pyc" "*.pyo" "*.nbi" "*.nbc")

# clean ignored/untracked files. Defaults to dry run.  Pass `-i` for interactive or `-f` for force remove.  Pass `-e ".venv"` to keep .venv.
[group("clean")]
sterilize +options="-n":
    git clean -x -d {{ options }}

# * Pre-commit -------------------------------------------------------------------------

# run pre-commit on all files
[group("lint")]
lint *commands: (pre-commit "run --all-files" commands)

# run pre-commit using manual stage on all files
[group("lint")]
lint-manual *commands: (pre-commit "run --all-files --hook-stage=manual" commands)

alias lint-all := lint-manual

# run prettier/markdownlint/pyproject-fmt
[group("lint")]
prettier: (lint "pyproject-fmt") (lint-manual "markdownlint")

[group("lint")]
ruff: (lint "ruff")

[group("lint")]
cog: (lint-manual "cog" "--verbose")

# update all supported additional dependencies
[group("lint")]
lint-upgrade: (pre-commit "autoupdate") lint-sync-deps

# sync dependencies (used primarily with lint-upgrade)
[group("lint")]
lint-sync-deps:
    [[ -f requirements/pre-commit-additional-dependencies.txt ]] && uv run tools/locker.py --upgrade requirements/pre-commit-additional-dependencies.txt || true
    just lint -v sync-pre-commit-deps || true
    just lint -v sync-uv-build-deps || true

# * User setup -------------------------------------------------------------------------

# Create .autoenv.zsh files
user-all:
    echo source ./.venv/bin/activate > .autoenv.zsh
    echo deactivate > .autoenv_leave.zsh

# * Testing ----------------------------------------------------------------------------

# run tests quickly with the default Python
[group("test")]
test *options:
    {{ UVRUN }} --group="test" --no-dev pytest {{ options }}

# test across versions
[group("nox")]
[group("test")]
test-all *options: (nox "-s test-all -- ++test-options" options)

# run tests and accept doctest results. (using pytest-accept)
[group("test")]
test-accept *options:
    DOCFILLER_SUB=False {{ UVRUN }} --group="test" --group="pytest-accept" --no-dev \
    pytest -v --accept {{ options }}

# coverage report
[group("test")]
coverage *options: (nox "-s coverage -- ++coverage" options)

# * Versioning -------------------------------------------------------------------------

# check/update version of package from scm
[group("version")]
version-scm:
    {{ UVX_WITH_OPTS }} hatchling version

# check version from python import
[group("version")]
version-import:
    {{ UVRUN }} --no-dev python -c 'import {{ IMPORT_NAME }}; print({{ IMPORT_NAME }}.__version__)' || true

[group("version")]
version: version-scm version-import

# * Requirements/Environment files -----------------------------------------------------

_requirements *options:
    just lint pyproject2conda-project --verbose || true
    uv run tools/locker.py --all-files {{ options }}

# Rebuild requirements, lock requirements, and run uv sync.  Pass --upgrade/-U to upgrade
[group("requirements")]
sync *options: (_requirements "--sync" options)

# Rebuild requirements, lock requirements, and run uv lock.  Pass --upgrade/-U to upgrade
[group("requirements")]
lock *options: (_requirements "--lock" options)

# Rebuild requirements, lock requirements, and run uv sync if .venv exists or uv lock if not.  Pass --upgrade/-U to upgrade
[group("requirements")]
requirements *options: (_requirements "--sync-or-lock" options)

# Upgrade pyproject.toml dependency min versions using uv-upx
[group("requirements")]
pyproject-upgrade-min-versions:
    uvx --from "uv-upx>=0.4.3" uv-upx upgrade run --no-sync

# Sync min versions in pyproject.toml with using tools/sync_uvx_tool_min_version.py
[group("requirements")]
sync-pyproject-min-versions: && lock
    # sync with pyprojects
    just lint sync-pyproject-min-versions -v || true

# Update/Upgrade all dependencies
[group("requirements")]
update-deps: (lock "--actions-lock" "--upgrade") sync-pyproject-min-versions lint-upgrade

# Actions lock
[group("requirements")]
actions-lock *options:
    uv run tools/locker.py --actions-lock {{ options }}

# * Typecheck --------------------------------------------------------------------------

TYPECHECK_UVRUN_OPTS := "--no-dev --group=type"

_typecheck *check_options:
    {{ UVRUN }} {{ TYPECHECK_UVRUN_OPTS }} {{ TYPECHECK }} {{ UVX_OPTS }} {{ check_options }}

# Run mypy (with optional args)
[group("typecheck")]
mypy *options: (_typecheck "-cmypy[faster-cache]" options)

# Run pyright (with optional args)
[group("typecheck")]
pyright *options: (_typecheck "-cpyright" options)

# Run pyright (with watch and optional args)
[group("typecheck")]
pyright-watch *options: (_typecheck "-c'pyright -w'" options)

# Run basedpyright (with optional args)
[group("typecheck")]
basedpyright *options: (_typecheck "-cbasedpyright" options)

# Run basedpyright (with watch and optional args)
[group("typecheck")]
basedpyright-watch *options: (_typecheck "-c'basedpyright -w'" options)

# Run basedpyright (with --verifytypes <package>)
[group("typecheck")]
basedpyright-verifytypes:
    {{ UVRUN }} --group=basedpyright --no-dev basedpyright --verifytypes {{ IMPORT_NAME }}

# Run ty (NOTE: in alpha)
[group("typecheck")]
ty *options: (_typecheck "-cty" options)

# Run ty with `--add-ignore` option to add ty: ignore statements
[group("typecheck")]
ty-add-ignores *options: (_typecheck "-c'ty check --add-ignore'" options)

# Run ty with `--fix` option to fix errors
[group("typecheck")]
ty-fix *options: (_typecheck "-c'ty check --fix'" options)

# Run pyrefly (Note: in alpha)
[group("typecheck")]
pyrefly *options: (_typecheck "-cpyrefly" options)

# Run pyrefly suppress
[group("typecheck")]
pyrefly-suppress *options: (_typecheck "-c'pyrefly suppress --comment-location=same-line'" options)

# Run pyrefly suppress --remove-unused
[group("typecheck")]
pyrefly-remove-unused *options: (_typecheck "-c'pyrefly suppress --remove-unused'" options)

# Run pylint (with optional args)
[group("lint")]
[group("typecheck")]
pylint:
    #!/usr/bin/env sh
    set -eu
    possible=("src" "tests" "noxfile.py" "tools" "scripts")
    options=()
    for d in "${possible[@]}"; do
        if [ -e "$d" ]; then
            options+=("$d")
        fi
    done
    {{ UVRUN }} {{ TYPECHECK_UVRUN_OPTS }} pylint {{ PYLINT_OPTS }} "${options[@]}"

# Run all checkers (with optional directories)
[group("typecheck")]
typecheck *options: (_typecheck "-cmypy[faster-cache] -cbasedpyright -cpyrefly -cty" options)

# Run checkers on tools
[group("tools")]
[group("typecheck")]
@typecheck-tools *files="noxfile.py tools/*.py":
    -just TYPECHECK_UVRUN_OPTS="--only-group=nox --only-group=typecheck-runner" _typecheck "-c'mypy[faster-cache] --strict' -cbasedpyright -cpyrefly -cty" {{ files }}
    just TYPECHECK_UVRUN_OPTS="--only-group=nox --only-group=pylint" pylint {{ files }}

# ** typecheck all

# typecheck across versions with nox (options are mypy, pyright, basedpyright, pylint, ty, pyrefly)
[group("nox")]
[group("typecheck")]
typecheck-all *checkers="mypy basedpyright": (nox "-s typecheck -- +m" checkers)

# * docs -------------------------------------------------------------------------------

# build docs.  Options {html, spelling, livehtml, linkcheck, open}.
[group("docs")]
[group("nox")]
docs *options="html": (nox "-s docs -- +d" options)

[group("docs")]
docs-version version="": (docs "html" prepend("++version=", version))

[group("docs")]
docs-html: (docs "html")

[group("docs")]
docs-clean-build: clean-docs docs

# create a release
[group("dist")]
[group("docs")]
docs-release message="update docs" branch="nist-pages":
    {{ UVX_WITH_OPTS }} ghp-import -o -n -m "{{ message }}" -b {{ branch }} docs/_build/html

[group("docs")]
docs-open: (docs "open")

[group("docs")]
docs-livehtml: (docs "livehtml")

# * dist -------------------------------------------------------------------------------

[group("dist")]
build:
    -rm -f dist/*
    uv build

_twine *options:
    {{ UVX_WITH_OPTS }} twine {{ options }}

[group("dist")]
publish: (_twine "upload dist/*")

[group("dist")]
publish-test: (_twine "upload --repository testpypi dist/*")

_uv-publish *options:
    uv publish --username __token__ --keyring-provider subprocess {{ options }}

_open_page site:
    uv run --no-project python -c "import webbrowser; webbrowser.open('https://{{ site }}/project/{{ PACKAGE_NAME }}')"

# uv publish
[group("dist")]
uv-publish: _uv-publish && (_open_page "pypi.org")

# uv publish to testpypi
[group("dist")]
uv-publish-test: (_uv-publish "--publish-url https://test.pypi.org/legacy/") && (_open_page "test.pypi.org")

# lint distribution
[group("dist")]
[group("lint")]
lint-dist: (_twine "check --strict dist/*")
    {{ UVX_WITH_OPTS }} check-wheel-contents dist/*.whl

# check the dist versions are correct
[group("dist")]
[group("lint")]
check-dist-version version:
    uv run --script tools/check_dist_version.py --version {{ version }} dist/*.whl dist/*.tar.gz

[group("dist")]
list-dist:
    tar -tzvf dist/*.tar.gz
    unzip -vl dist/*.whl
    du -skhc dist/*

# * GitHub cli -------------------------------------------------------------------------

# sync labels with template
[group("tools")]
gh-label-sync:
    gh label clone usnistgov/cookiecutter-nist-python

# * Other tools ------------------------------------------------------------------------

# Run ipython with ephemeral current environment
[group("tools")]
ipython *options:
    {{ UVRUN }} --group=ipython ipython {{ options }}

[group("tools")]
rooster-release *options="":
    {{ UVX_WITH_OPTS }} rooster release {{ options }}

# tuna analyze load time:
[group("tools")]
tuna-import:
    {{ UVRUN }} --no-dev python -X importtime -c 'import {{ IMPORT_NAME }}' 2> tuna-loadtime.log
    {{ UVX_WITH_OPTS }} tuna tuna-loadtime.log
    rm tuna-loadtime.log

# create README.pdf
[group("tools")]
readme-pdf:
    pandoc -V colorlinks -V geometry:margin=0.8in README.md -o README.pdf

# update templates
[group("tools")]
copier-update *options="":
    {{ UVX_WITH_OPTS }} --with copier-template-extensions \
    copier update --trust -A \
    -r main \
    {{ options }}
