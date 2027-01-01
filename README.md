# flatpak-repo

A signed Flatpak repository for your own apps, hosted at home. Each app's GitHub Actions
builds a `.flatpak` file for every release; the updater here fetches new releases, signs them
and adds them to one repository, which nginx serves. PCs add the repository once and get new
versions through `flatpak update` or Discover.

- `update.sh`: the updater.
- `compose.yaml`, `env.example`: runs it, plus nginx, with stock images only, so it also works
  where compose cannot build images (TrueNAS, Unraid).
- `examples/flatpak-release.yml`: the GitHub Actions workflow for an app.

## Setting up the server

On any always-on machine with Docker or Podman, copy this folder to it, then:

    cp env.example .env         # fill in REPO_URL, SOURCES and GITHUB_TOKEN
    docker compose up -d

`SOURCES` lists the apps as `owner/repo:file`, separated by spaces, for example
`AVerdaasdonk/Kadenza:kadenza-x86_64.flatpak`. The token is a fine-grained GitHub token with
read-only *Contents* access to just those repositories (public ones need no access).

**TrueNAS SCALE:** put `update.sh` in a folder such as `/mnt/tank/apps/flatpak-repo`, then
*Apps → Discover Apps → ⋮ → Install via YAML* with `compose.yaml`, where the `./` paths become
that folder and the `${…}` values are filled in. Check that `update.sh` is a file there before
starting: if the path is wrong, Docker makes an empty folder with that name and the updater fails
with "Is a directory".

The updater checks for new releases every hour (`INTERVAL`). Its log shows `Published` when it
added one; otherwise it stays quiet. Everything lives in `data/`:

- `data/gnupg`: the signing key, made on first start. **Back it up**: with a new key, every PC
  has to add the repository again.
- `data/repo`: the repository. nginx does not run as root, so the updater makes it readable for
  everyone. If the log says it could not, give *everyone* read access to that folder in the NAS's
  permission settings.
- `data/state`: the last release seen per source.

To add a bundle by hand, put it in `data/` and run
`docker compose run --rm updater --import /data/myapp-x86_64.flatpak`.

## Adding an app

1. In the app's repository, copy `examples/flatpak-release.yml` to `.github/workflows/` and fill
   in the manifest, app ID and file name. Releasing is then `git tag v1.2.3 && git push origin
   v1.2.3`.
2. Give the token read access to that repository.
3. Add `owner/repo:file` to `SOURCES` and restart the updater.

The server signs whatever it fetches with your key, so only add sources you trust. It reads
GitHub releases only, and one file per source: an app for x86_64 and ARM needs two entries.

## On each PC

    flatpak install --user http://nas.local:8080/com.example.MyApp.flatpakref

This adds the repository as `home` (`REPO_NAME`), with Flathub for runtimes. Once it is added,
other apps are `flatpak install --user home <app-id>`, and `flatpak update` brings new versions.
To add only the repository:

    flatpak remote-add --user --if-not-exists home http://nas.local:8080/home.flatpakrepo
