# nas-flatpak-repo

Your own signed Flatpak repository, on a NAS or home server, for apps you build with GitHub
Actions. Install your apps on every PC once, then get new versions with `flatpak update` or
Discover, just like apps from Flathub.

```
 app repo ──tag v1.2.3──▶ GitHub Actions ──▶ release with app.flatpak
                                                     │
                          NAS: updater ◀──checks─────┘
                                 │  signs, adds
                                 ▼
                          Flatpak repository ──nginx──▶ flatpak install / update on your PCs
```

- **One repository for several apps**, signed with a key that never leaves your server.
- **Stock images only** (Debian and nginx): nothing to build, so it also runs where compose
  cannot build images, such as TrueNAS SCALE and Unraid.
- **Private app repositories** work, with a read-only token.
- **Small**: one shell script. The updater pulls releases, so the server needs no inbound access
  from the internet.

For a public or team repository with uploads from CI, look at
[flat-manager](https://github.com/flatpak/flat-manager), which Flathub uses.

## Contents

- `update.sh`: the updater.
- `compose.yaml` and `env.example`: run the updater and nginx.
- `examples/flatpak-release.yml`: a GitHub Actions workflow that builds an app's Flatpak for
  each version tag and attaches it to a release.

## Quick start

On a machine with Docker or Podman:

    git clone https://github.com/AVerdaasdonk/nas-flatpak-repo.git
    cd nas-flatpak-repo
    cp env.example .env         # fill in REPO_URL and SOURCES (see below)
    docker compose up -d

Then, on each PC:

    flatpak install --user http://nas.local:8080/com.example.MyApp.flatpakref

## Settings

Set in `.env`, or under `environment:` in the compose file.

| Setting | Default | Meaning |
|---|---|---|
| `REPO_URL` | (required) | The address your PCs use to reach the server, such as `http://192.168.1.10:8080/` |
| `SOURCES` | (empty) | The apps, as `owner/repo:file`, separated by spaces, such as `AVerdaasdonk/Kadenza:kadenza-x86_64.flatpak`. The file is the one attached to the app's GitHub releases |
| `GITHUB_TOKEN` | (empty) | Only for private repositories: a fine-grained token with read-only *Contents* access to just those repositories |
| `REPO_NAME` | `home` | The name PCs give the repository (`flatpak remote`) |
| `REPO_TITLE` | `Home apps` | Its title, shown in Discover and GNOME Software |
| `INTERVAL` | `3600` | Seconds between checks for new releases |
| `PORT` | `8080` | The port nginx listens on (compose file only) |

## TrueNAS SCALE and Unraid

1. Make a folder for it, such as `/mnt/tank/apps/flatpak-repo`, and copy `update.sh` into it.
   Check that it arrived as a file: if the path in the YAML is wrong, Docker creates an empty
   folder with that name, and the updater fails with "Is a directory".
2. TrueNAS: *Apps → Discover Apps → ⋮ → Install via YAML*. Unraid: the *Docker Compose
   Manager* plugin, *Add New Stack*.
3. Paste `compose.yaml`, with the `./` paths replaced by that folder and the `${…}` values
   filled in.

## On your PCs

    flatpak install --user http://nas.local:8080/com.example.MyApp.flatpakref

This adds the repository as `home`, with Flathub for the runtimes, and installs the app. After
that, other apps from it are `flatpak install --user home <app-id>`, and `flatpak update` brings
new versions. To add only the repository:

    flatpak remote-add --user --if-not-exists home http://nas.local:8080/home.flatpakrepo

Everything is signed, so plain HTTP on your own network is fine: Flatpak refuses anything not
signed with your key.

## Adding an app

1. In the app's repository, copy `examples/flatpak-release.yml` to `.github/workflows/` and fill
   in the manifest, app ID and file name at the top. A release is then
   `git tag v1.2.3 && git push origin v1.2.3`.
2. For a private repository, give the token read access to it.
3. Add `owner/repo:file` to `SOURCES` and restart the updater.

The updater signs whatever it fetches with your key, so only add sources you trust.

## Running it

- **Logs**: the updater logs when it adds and publishes a release, and when a check fails. It
  stays quiet otherwise.
- **`data/gnupg`** holds the signing key, made on first start. **Back it up.** With a new key,
  every PC has to add the repository again.
- **`data/repo`** is the repository that nginx serves. nginx does not run as root, so the updater
  makes it readable for everyone. If the log says it could not, give *everyone* read access to
  that folder in the NAS's permission settings.
- **`data/state`** remembers the last release seen per source. Delete a file there to fetch that
  release again.
- **By hand**: put a bundle in `data/` and run
  `docker compose run --rm updater --import /data/myapp-x86_64.flatpak`.

## Limitations

- It reads GitHub releases only, and only each repository's latest release (no pre-releases).
- One file per source: an app for x86_64 and ARM needs two entries.
- The updater installs its tools at every start, which takes a few seconds and needs internet.

## Licence

GNU General Public License v3.0 or later: see [LICENSE](LICENSE).
