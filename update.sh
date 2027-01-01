#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Keeps one signed Flatpak repository up to date with the latest GitHub releases of several apps.
#   update.sh                 checks now and then every $INTERVAL seconds
#   update.sh --once          checks once
#   update.sh --import FILE   adds a .flatpak bundle from disk instead
# $SOURCES lists what to fetch, separated by spaces or new lines: owner/repo:file-in-the-release,
# such as AVerdaasdonk/Kadenza:kadenza-x86_64.flatpak.
# Everything is kept in $DATA: the repository (served by the web server) in $DATA/repo,
# the signing key in $DATA/gnupg. Back up the key: without it, every PC has to add the
# repository again.
set -euo pipefail
umask 022

DATA=${DATA:-/data}
SOURCES=${SOURCES:-}
REPO_NAME=${REPO_NAME:-home}
REPO_TITLE=${REPO_TITLE:-Home apps}
INTERVAL=${INTERVAL:-3600}
: "${REPO_URL:?Set REPO_URL to the address the other PCs use, such as http://nas.local:8080/}"
REPO_URL=${REPO_URL%/}/

repo=$DATA/repo
state=$DATA/state
export GNUPGHOME=$DATA/gnupg

log() { echo "$(date '+%F %T') $*"; }

# GITHUB_TOKEN is only needed for private repositories (or more than 60 requests an hour).
github() {
    local auth=()
    [[ -n ${GITHUB_TOKEN:-} ]] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
    curl -fsSL "${auth[@]}" -H "X-GitHub-Api-Version: 2022-11-28" "$@"
}

setup() {
    if [[ ! -e $GNUPGHOME/key-id ]]; then
        log "Making the signing key"
        mkdir -p "$GNUPGHOME"
        chmod 700 "$GNUPGHOME"
        gpg --batch --passphrase '' --quick-gen-key "$REPO_TITLE Flatpak repository" ed25519 sign never
        gpg --list-keys --with-colons | awk -F: '/^fpr/ { print $10; exit }' >"$GNUPGHOME/key-id"
    fi
    key=$(cat "$GNUPGHOME/key-id")
    public=$(gpg --export "$key" | base64 -w0)
    mkdir -p "$state"
    if [[ ! -e $repo/config ]]; then
        log "Making the repository"
        ostree init --mode=archive-z2 --repo="$repo"
    fi
    # Written every time, so that a changed REPO_URL or title is picked up.
    cat >"$repo/$REPO_NAME.flatpakrepo" <<EOF
[Flatpak Repo]
Title=$REPO_TITLE
Url=$REPO_URL
GPGKey=$public
EOF
    describe
}

# One .flatpakref per app, for installing it (and adding the repository) with one command.
describe() {
    local ref id branch
    rm -f "$repo"/*.flatpakref
    while read -r ref; do
        IFS=/ read -r _ id _ branch <<<"$ref"
        cat >"$repo/$id.flatpakref" <<EOF
[Flatpak Ref]
Title=$id
Name=$id
Branch=$branch
Url=$REPO_URL
IsRuntime=false
SuggestRemoteName=$REPO_NAME
RuntimeRepo=https://dl.flathub.org/repo/flathub.flatpakrepo
GPGKey=$public
EOF
    done < <(ostree refs --repo="$repo" | grep '^app/' | sort -u)
    # The web server does not run as root. Some NAS datasets give new files no access for others.
    chmod -R a+rX "$repo" ||
        log "Could not make $repo readable for everyone; the web server cannot serve it (see the README)"
}

add() {
    flatpak build-import-bundle --no-update-summary --gpg-sign="$key" "$repo" "$1"
}

publish() {
    flatpak build-update-repo --title="$REPO_TITLE" --gpg-sign="$key" \
        --generate-static-deltas --prune --prune-depth=3 "$repo"
    describe
}

# Adds the latest release of one source if it is new. Returns 1 if there was nothing new and
# 2 if it failed. (set -e does not apply here, since it is called from an if.)
fetch() {
    local github_repo=${1%%:*} asset=${1#*:} release tag id file seen
    seen=$state/${1//[\/:]/_}
    release=$(github "https://api.github.com/repos/$github_repo/releases/latest") || return 2
    tag=$(jq -r .tag_name <<<"$release") || return 2
    if [[ $tag == "$(cat "$seen" 2>/dev/null)" ]]; then
        return 1
    fi
    id=$(jq -r --arg name "$asset" '.assets[] | select(.name == $name) | .id' <<<"$release")
    if [[ -z $id ]]; then
        log "$github_repo $tag has no $asset (yet)"
        return 1
    fi
    log "Adding $github_repo $tag"
    file=$(mktemp -p "$DATA" bundle.XXXXXX)
    if ! github -H "Accept: application/octet-stream" -o "$file" \
        "https://api.github.com/repos/$github_repo/releases/assets/$id" || ! add "$file"; then
        rm -f "$file"
        return 2
    fi
    rm -f "$file"
    echo "$tag" >"$seen"
}

check() {
    local source changed=
    for source in $SOURCES; do
        if [[ $source != */*:* ]]; then
            log "Skipping $source: write it as owner/repo:file"
        elif fetch "$source"; then
            changed=1
        elif [[ $? -ne 1 ]]; then
            log "Checking $source failed; trying again later"
        fi
    done
    if [[ -n $changed ]]; then
        publish
        log "Published"
    fi
}

setup
case ${1:-} in
--import)
    add "${2:?Give the .flatpak file}"
    publish
    log "Published $2"
    ;;
--once) check ;;
*)
    [[ -n $SOURCES ]] || log "SOURCES is empty: nothing to fetch"
    while true; do
        check
        sleep "$INTERVAL"
    done
    ;;
esac
