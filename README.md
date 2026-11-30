# HomeServer

## Deployment with comin

Comin polls this repository's `master` branch and deploys
`nixosConfigurations.desktop` on the server. Its actual hostname remains
`nixos`. Testing branches are disabled. The public HTTPS remote needs no GitHub
credential, and metrics listen only on `127.0.0.1:4243`.

Commit `flake.lock` alongside configuration changes. To update dependencies,
run `nix flake update` in a development checkout, build the system, then commit
and push the lock file. Comin deploys committed versions; it does not update
the lock file itself.

```sh
nix build .#nixosConfigurations.desktop.config.system.build.toplevel
```

### First installation

Preserve the server's existing `flake.lock` before adding comin, then run
`nix flake lock` to add the new input without upgrading existing inputs.
Build and publish the configuration to `master` before enabling the service,
so its first fetch includes comin itself.

From the server checkout containing that committed configuration:

```sh
sudo nixos-rebuild switch --flake .#desktop
systemctl status comin
journalctl -u comin -n 100 --no-pager
```

This server currently uses a wrapper flake in `/etc/nixos` with a `my-config`
input pointing to this repository. After publishing the change, update that
input once and rebuild from the wrapper instead:

```sh
sudo nix flake update --flake /etc/nixos my-config
sudo nixos-rebuild switch --flake /etc/nixos#desktop
```

Comin then fetches the repository directly. The wrapper is a manual fallback;
update its `my-config` input before using it to rebuild a newer Git revision.

Keep `/etc/tailscale/authkey` provisioned on the server. Comin does not manage
this existing runtime secret. No reboot is scheduled by this configuration.

### SSH access

OpenSSH requires a public key and is reachable only over the Tailscale
network. Tailscale's built-in SSH server is explicitly disabled for both
existing enrollment and future logins. Password, keyboard-interactive, and
root SSH logins are disabled.

Connect to the server's Tailscale name or address using an authorized SSH key.
Tailscale's network policy must allow the connection; OpenSSH then checks the
key against its authorized keys. The existing Bitwarden-managed HomeServer
key is installed in the user's local `~/.ssh/authorized_keys` file.

The firewall fully trusts `tailscale0`, allowing every port over Tailscale.
The LAN interface `enp1s0` is not trusted; it allows only the service ports
listed below. SSH is not in that list. This uses ordinary NixOS interface
firewall options, without custom commands or socket activation.
If Tailscale access is unavailable, recovery requires the local console;
there is no direct LAN SSH fallback.

### Local desktop

Log in as `nirdala` at the PC's text console and run `niri-session`.
Niri starts Noctalia with its default appearance. Use the Windows/Super key
with **Space** for the app launcher, **Enter** for Kitty, **S** for the control
center, or **Shift+,** for Noctalia settings. **Super+Shift+/** lists the
shortcuts. **Super+Shift+E** opens the exit prompt and returns you to the
console after confirmation.

### Interactive shell

The `nirdala` account uses fish directly as its login shell. Home Manager
provides Starship and fzf integrations, native fish suggestions/highlighting,
and the Mac's `ls`, `ll`, `lt`, `cat`, and `find` abbreviations. Ctrl-R searches
history, Ctrl-T searches files/directories with bat/eza previews, and Alt-C
changes directory. Abbreviations expand only while typing interactively.

`!!` inserts the previous command, `!$` its last argument, and `!*` all of its
arguments. Press Space after the abbreviation to inspect it before running it.
Quoted arguments are preserved. The argument shortcuts are intended for simple
commands, not full Bash history expansion of pipelines or compound commands.

The two-line prompt shows the directory, SSH identity, command duration, and
clock. Icons use the SSH client's font. macOS-specific Homebrew and Hermit
initialization is not installed on the server. Previous zsh history is kept
but is not automatically imported into fish.

Remote command strings now use fish syntax. Scripts retain their explicit
interpreters; to send Bash syntax, use an explicit Bash session, for example:

```sh
ssh homeserver 'bash -s' <<'BASH'
for item in a b; do printf '%s\n' "$item"; done
BASH
```

For troubleshooting without interactive integrations, use
`ssh -t homeserver 'fish --no-config'` or `ssh -t homeserver 'bash --noprofile --norc'`.

### LAN service access

| Service | TCP ports | UDP ports |
| --- | --- | --- |
| DNS | 53 | 53 |
| HTTP, HTTPS, HTTP/3 and ingress | 80, 443 | 443 |
| Kubernetes API | 6443 | — |
| qBittorrent web UI and peers | 8080, 42715 | 42715, 6771 |
| Jellyfin and media discovery | 8096 | 7359, 1900 |
| Jackett | 9117 | — |
| Existing Traefik NodePorts | 31134, 31731 | — |

The qBittorrent peer port comes from its existing persisted settings; update
the allowlist if that port changes. Kubernetes manages its own forwarding
and published NodePorts, so new Kubernetes exposures also require review.
This single-node cluster does not need LAN access to etcd, kubelet, or VXLAN
ports. Tailscale's WireGuard transport port remains opened by its NixOS module.

The existing `*.homeserver.com` DNS records still point to the Tailscale IP;
direct LAN access uses `192.168.0.200`. This change does not modify DNS routing.

### Recovery

Stop comin before a manual rollback so automatic deployment does not compete
with recovery:

```sh
sudo systemctl stop comin
sudo nixos-rebuild switch --rollback
```

Publish a corrective commit (or a Git revert) on `master`, then start comin
again. Avoid rewriting deployment history with a force push. Comin retains
five successful boot entries; avoid manually deleting those generations if
you need them for recovery. A system rollback does not restore application
databases or other mutable data.

## Weekly dependency updates

The `Weekly updates` GitHub Actions workflow runs Sundays at 02:23 UTC
(03:23 in Belgrade in winter, 04:23 in summer), and can also be started from
the Actions page. It runs `nix flake update` for all inputs, including nixpkgs,
Home Manager, comin, sops-nix, the age fork, and their locked dependencies.
Configured repository URLs and release branches remain unchanged.

Each update creates a bot PR and explicitly dispatches `Validate NixOS`.
This avoids requiring a human to approve CI triggered by `GITHUB_TOKEN`.
Validation builds `nixosConfigurations.desktop.config.system.build.toplevel`
at the exact PR revision, with lock-file writes disabled. A separate job posts
the required `NixOS system build` commit status and merges only successful,
bot-authored, lock-only updates. It verifies that the PR head and `master`
still match the validated revisions. The lock graph check permits revision,
content-hash, and timestamp updates for every dependency, while preserving
source identities, branch selections, and dependency wiring. Changes to those
require manual review, including upstream additions or removals of dependencies.
A changed base requires revalidation; it is never merged using a stale build.

`master` must require the `NixOS system build` status with strict/up-to-date
checks. The repository must permit GitHub Actions to create pull requests.
No personal access token is used by these update/build workflows. Human PRs
are validated but are not automatically merged. No reboot is scheduled.

To revalidate an existing same-repository PR, dispatch `Validate NixOS` with
its PR number. Only eligible weekly bot PRs can use `auto_merge=true`.

## Disk cleanup

Nix garbage collection runs every Monday at 04:00 in the server's
Europe/Belgrade timezone and catches up after downtime. It removes only
unreferenced store paths; it does not delete retained system or Home Manager
generations, comin rollback generations, or downloads.

Persistent systemd journals are limited to 1 GiB. Journald removes older
archived journal files as logs rotate; this limit does not cover separate
application log files such as Caddy's logs.

To run the same cleanup immediately, including rotating active journals:

```sh
sudo systemctl start nix-gc.service
sudo journalctl --rotate --vacuum-size=1G
```

## Failure reporting

CI failures in either update or validation workflows create a sanitized issue
in this repository with a workflow run link. No log text is copied into issues.

On the server, `homeserver-reporting.timer` samples comin every two minutes;
build and deployment hooks also request a sample. It detects fetch, evaluation,
build, deployment and unavailable-comin failures, including recent generation
history. Events and bounded diagnostic snapshots are persisted under
`/var/lib/homeserver-reporting/events/` with root-only access. Repeated identical
failures reuse the same incident. Delivery failures retain the local queue.

Public server issues contain **only** a fixed machine label, phase, validated
commit SHA, and incident ID. Error text, commit messages, status snapshots, and
journal excerpts never enter the issue payload. A future repair worker must
retrieve diagnostics through authenticated server access. Issues are historical
records and are not automatically closed: verify the current deployment before
repairing or resolving an incident. This does not monitor application health,
or detect a powered-off/disconnected machine from outside the server.

### Reporting token through SOPS

CI reports use `GITHUB_TOKEN` and work without a separate credential. Server
reports use a fine-grained GitHub token limited to this repository, with
**Issues: Read and write** and **Metadata: Read** only.

The `quantum-secrets` input pins the public
[QuantumSecrets repository](https://github.com/Noot-tooN/QuantumSecrets).
Its `hosts/homeserver.yaml` contains the SOPS-encrypted `github_reporting_token`.
HomeServer decrypts it using `/var/lib/sops-nix/key.txt`; automatic identity
generation and SSH-key imports remain disabled.

SOPS installs `/run/secrets/github-reporting-token` as root:root mode `0400`.
The reporting service receives a private copy through systemd `LoadCredential`,
and is restarted when the secret changes. Neither the plaintext token nor the
private identity is stored in Git or the Nix store. Do not put the token in
command arguments or an issue.

To rotate the token, encrypt its replacement on HomeServer, publish the updated
ciphertext to QuantumSecrets, then update the `quantum-secrets` flake input and
deploy. The weekly all-input update can also pick up the new ciphertext.
Create the replacement before revoking the old token when possible.

```sh
systemctl status homeserver-reporting.timer
sudo journalctl -u homeserver-reporting.service -n 30 --no-pager
sudo systemctl start homeserver-reporting.service
```

Once the token is provisioned, delivery resumes on the next timer run. To test
GitHub delivery without breaking comin, run
`sudo homeserver-report-failures --self-test`; it creates one deduplicated test
incident, which can be closed afterward.


## Home dashboard and HTTPS

Open **https://homeserver.tail0fa2e4.ts.net/** while connected to Tailscale.
Homer provides links to the existing services:

| Service | Trusted URL | Backend |
| --- | --- | --- |
| Dashboard | `https://homeserver.tail0fa2e4.ts.net/` | Static Homer files in the Nix store |
| Heating | `https://homeserver.tail0fa2e4.ts.net/heating/` | `127.0.0.1:3000` |
| Torrents | `https://homeserver.tail0fa2e4.ts.net/torrents/` | `127.0.0.1:8080` |
| Media | `https://homeserver.tail0fa2e4.ts.net/media/` | `127.0.0.1:8096` |
| HolyArrs | `https://homeserver.tail0fa2e4.ts.net/holyarrs/` | `127.0.0.1:6262` |
| Jackett | `https://homeserver.tail0fa2e4.ts.net/jackett/` | `127.0.0.1:9117` |

`modules/home-dashboard.nix` owns the dashboard, service links, HTTPS proxies,
and the heating app's allowed browser origin. Homer is served by the existing
Caddy process; it has no separate application server, database, or API secrets.
All services share HTTPS port 443; their backend ports stay internal to the
proxy. Heating, Jellyfin and Jackett use their configured URL prefixes;
qBittorrent's prefix is stripped by Caddy and its cookie path is rewritten.
Paths share a browser origin (unlike separate ports); cookie paths are not a
security boundary. The former HTTPS service ports redirect to the new paths.
For qBittorrent, Caddy normalizes the upstream Host and only the matching public
Origin/Referer to its backend address. Foreign Origin/Referer headers are
rejected before proxying. qBittorrent's host and CSRF checks stay enabled, and
its runtime settings are not rewritten.

Enable **HTTPS Certificates** in the Tailscale admin console's DNS settings.
`services.tailscale.permitCertUid = "caddy"` lets Caddy obtain and automatically
renew the publicly trusted certificate from tailscaled. No CA installation on
client devices or manual certificate renewal is needed. Certificate issuance
publishes the machine's full DNS name in Certificate Transparency logs; it does
not make the services publicly reachable. Tailscale access policy still applies.

Traefik owns external ports 80/443 through k3s ServiceLB. The Nix-managed routes
pass dashboard TLS through to Caddy on 8444 and HTTP to its redirect listener
on 8081. These backend ports are allowed on `cni0`, with endpoint `10.42.0.1` for
this single-node cluster. Access uses the existing trusted
`tailscale0` interface; no additional LAN firewall ports are opened. HTTPS is
terminated by Caddy, and application traffic then stays on the server.

HTTP visits redirect to HTTPS. The former `heating.homeserver.com`,
`torrent.homeserver.com`, and `media.homeserver.com` addresses redirect to the
new URLs. Old HTTPS bookmarks still need the old internal CA before a redirect
can run, so replace them with the dashboard links. The local DNS aliases cannot
get public certificates without ownership of that domain.

Jellyfin's `network.xml` BaseUrl and Jackett's `ServerConfig.json`
BasePathOverride are maintained by `scripts/service_base_path.py` in service
pre-start hooks. It preserves other settings, writes atomically as the service
user, and keeps a private `.before-subpath` backup before the first change.
It fails on malformed settings rather than resetting them. If rolling back to
root hosting, reset those two fields while the services are stopped; rolling
back Nix alone does not revert persistent application settings. Media clients
and Jackett integrations using direct backend URLs may need `/media` or
`/jackett` added to their server URL.

### HolyArrs first run

1. Open **HolyArrs** on the dashboard and create the owner account. Settings and
   credentials persist in `/var/lib/holyarrs`. Enter credentials in the app.
2. In **Settings → Downloaders**, add qBittorrent at `http://127.0.0.1:8080`
   with your Web UI credentials. Allow local network access for this connection,
   use the dedicated category `holyarrs`, and select the option to leave torrents
   seeding after import. Save and run **Test**. Both services see
   `/srv/holyarrs-media/downloads` at the same path.
3. In **Settings → Sources**, add Knaben or TorrentsCSV from **Built-in site**
   and test each enabled source. Jackett is independent of this setup.
4. Choose the applicable library folders under `/srv/holyarrs-media`:
   `movies`, `shows` and `music`. In Jellyfin's library settings add those
   folders to the matching libraries.
5. In HolyArrs's media server settings, add Jellyfin at
   `http://127.0.0.1:8096/media` with a dedicated Jellyfin API key. Allow the
   local connection and run the connection test. Import a file you have
   permission to use and verify it appears in Jellyfin.

The NixOS module pins the upstream Linux executable. To check service readiness
on the server, run `curl --fail http://127.0.0.1:6262/holyarrs/readyz`.

### Heating application

Sign in with your OCSTAT account; credentials are not stored in Nix or SOPS.
Sessions live in memory, so a service restart or a move to the new hostname
requires signing in again. Only the configured browser origin can submit edits.
Schedule read-back still uses the previously authorized manufacturer TCP
service on port 8800; browser traffic uses HTTPS.

The application revision is explicitly pinned in `flake.nix`. To upgrade it,
publish the reviewed SmartThermWeb commit, replace that revision, run
`nix flake lock`, and build `.#nixosConfigurations.desktop.config.system.build.toplevel`.
Commit and push HomeServer changes through the required PR checks to `master`;
comin performs the switch. Do not run a temporary application server for normal use.

```sh
systemctl status smartthermweb caddy tailscaled
journalctl -u smartthermweb -n 50 --no-pager
curl --fail http://127.0.0.1:3000/api/health
```

A running dashboard does not confirm physical thermostat synchronization;
“Accepted by server” retains its existing meaning. Deploying the service never
logs in or changes a thermostat automatically.
