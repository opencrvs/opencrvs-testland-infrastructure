# Changelog

## 2.2.0 Release Candidate

### Improvements

- Sync GitHub env to Kubernetes (the first step of Deploy Dependencies) now saves the SSH host keys of the backup server in the secret `backup-server-host-keys` of the `opencrvs-deps-<environment>` namespace, for `BACKUP_HOST` and `RESTORE_HOST`. The backup and restore jobs of the dependencies chart connect only to a backup server that presents one of these keys (`backup.backup_server_keys_secret`, needs the chart of the same release). The secret is created once and never changed. When a backup server presents another host key later, for example after it was reinstalled, the workflow fails before it deploys anything, lists the fingerprints and says how to continue. To pin a host that was added later, or to accept a new key, delete the secret and run the workflow again

### New features

- Container registry other than Docker Hub. The `DOCKERHUB_ACCOUNT`, `DOCKERHUB_REPO`, `DOCKER_USERNAME` and `DOCKER_TOKEN` secrets are renamed to `REGISTRY_ORGANISATION`, `REGISTRY_REPOSITORY`, `REGISTRY_USERNAME` and `REGISTRY_TOKEN`, the new variable `REGISTRY_HOST` (default `docker.io`) sets the registry, and the pull secret is now `registry-credentials`. The secrets migration workflow copies the secrets, and `dockerhub-credentials` is still created next to the new pull secret [#14209](https://github.com/opencrvs/opencrvs-core/issues/14209)

## 2.1.4

### Bug fixes

- The repository now uses pnpm throughout. `package.json` already required pnpm, so `yarn` and `yarn environment:init` failed, but the repository still shipped a `yarn.lock` and the docs said to use yarn. `yarn.lock` is replaced by `pnpm-lock.yaml` with the same dependency versions, and the docs now say `pnpm install` and `pnpm environment:init`.

## 2.1.3

### Improvements

- Provision Infrastructure, Deploy Dependencies and Deploy OpenCRVS now start with the new `Check private network` workflow. The workflow fails if `DOMAIN`, `KUBE_MASTER_NODE` or `KUBE_API_HOST` is reachable from the public internet. It tests TCP ports 22, 80 and 443 on `DOMAIN`, and ports 22, 80, 443, 6443, 2379, 2380, 10250, 10257, 10259, 179 and 5473 on the two Kubernetes hosts. To skip the check, set the `PRIVATE_NETWORK_REQUIRED` variable of the GitHub environment to `false` [#14225](https://github.com/opencrvs/opencrvs-core/issues/14225)
- The manual approval of GitHub Actions workflows is now required unless the `APPROVAL_REQUIRED` environment variable is explicitly set to `false`, and the user who started a workflow can no longer approve it. The `GH_APPROVERS` variable must list at least one user other than the person starting the workflow (at least 3 for `Clear all environment data`, so 4 users in total)
- Provision Infrastructure and Reset 2FA now check the SSH host keys of the nodes in `~/.ssh/known_hosts` of the runner user (`provision`).
- The Kubernetes runner image is now pinned to a release tag of the runner repository (`arc_scale_set_runner_version: v2.2`) instead of `latest`, so changes on its `develop` branch no longer reach the clusters before a release. The image of the tag is rebuilt weekly, so base image and OS package updates still arrive
- metrics-server is installed at a pinned version (`metrics_server_version`, v0.9.1), it no longer installs the latest release at provision time. Renovate proposes new versions
- k9s is installed at a pinned version (`k9s_version`, v0.51.0), it no longer installs the latest release at provision time. Renovate proposes new versions

### Bug fixes

- Backup and restore workflows no longer read the non-existent `job-name` input in the approval step, the approval issue title and text now describe the operation
- `convert-backup.sh` no longer leaves decrypted backup data on the backup server (all plaintext is kept in a private temporary directory that is always removed on exit) and no longer passes the passphrase on the command line
- Backup rotation on the backup server no longer runs as root. The script is installed root-owned as `/usr/local/sbin/opencrvs-rotate-backups.sh`, the cron job runs as `backup`, and directory names are matched strictly and passed to `rm` NUL-delimited.
- Restore, Deploy OpenCRVS, Validate pre/post deploy, Reset 2FA and Start a new release workflows check their text inputs (backup date, image tags, stage, user name, release version and target branch) against the expected format and pass them to scripts as environment variables. The backup date check in Restore now reads the `backup-date` input, and the `reset-2fa.yml` playbook checks the user name as well
- Pre-deploy validation in the Deploy OpenCRVS workflow now starts after the approval step
- Two-factor authentication set-up is now done by sshd (`ForceCommand`, `/usr/local/sbin/opencrvs-require-2fa.sh`) and not by `.profile`. A user that has not set it up yet can only open an interactive login, where the set-up starts. Commands, `scp`, `sftp` and `ssh -T` ask the user to log in interactively first. The provisioning user, the backup user and users with `two_factor: false` are not affected. A script that logs in as any other user must use a user with `two_factor: false`
- Users with the `operator` role no longer get sudo rules for `cat`, `less` and `tail`, which could be escalated to a root shell or used to read any file. Operators are now members of the `adm` group, so `less`, `tail` and `cp` read system logs in `/var/log` and the journal without sudo. Container logs are available with `kubectl logs`, and `/opt/opencrvs` is already readable by everyone. Access to `/data` through sudo is removed, and previously created operator sudoers files are deleted when the playbook runs
- SSH keys of users are now exactly the `ssh_keys` of the inventory, so a removed key loses access when the playbook runs with the `users` tag. When `additional_keys_for_provisioning_user` is set, it replaces all keys of the provisioning user and must include the key the provisioning connects with. Removed users lose their sudo rules, `~/.ssh` and `~/.kube`
- Only `admin` users get `cluster-admin` now. Operators get a read-only Kubernetes role: no secrets, `exec`, port-forward or changes. Kubernetes access of removed users is withdrawn when the playbook runs with the `users` tag. Client certificates are valid for 400 days (`kube_user_cert_days`), so run the playbook at least once in that time
- Added `e2e.yml` workflow that runs Playwright tests from the `COUNTRYCONFIG_REPOSITORY` repository against an environment. `deploy-opencrvs.yml` calls it after post-deploy validation when the environment has `E2E_ENABLED=true` (configured with `environment:init`). [#13345](https://github.com/opencrvs/opencrvs-core/issues/13345)

## 2.1.0 Release

### Improvements

- Added Ubuntu 26.04 support to OpenCRVS infrastructure [#13111](https://github.com/opencrvs/opencrvs-core/issues/13111)
- Upgraded Kubernetes to v1.36 [#13177](https://github.com/opencrvs/opencrvs-core/issues/13177)
- Upgraded Traefik helm chart to 41.0.2 [#13291](https://github.com/opencrvs/opencrvs-core/issues/13291)
- Retrieve ENCRYPTION_KEY from backup server [#10927](https://github.com/opencrvs/opencrvs-core/issues/10927)

### Bug fixes

- Make provision user and group ids not rely on hardcoded values [#13192](https://github.com/opencrvs/opencrvs-core/issues/13192)

## 2.0.2 Release

## 2.0.1 Release

### New features

- Migration script to convert backup files taken by OS cronjob into k8s compatible format [#13099](https://github.com/opencrvs/opencrvs-core/issues/13099)

### Bug fixes

- Always restart the Kubernetes self-hosted runner during deployment to ensure the latest runner image and configuration changes are applied. [#332](https://github.com/opencrvs/infrastructure/pull/332)
- Testing outbound HTTPS connectivity instead of ping [#338](https://github.com/opencrvs/infrastructure/pull/338)
- Run differencial backup as non-root user after pgbackrest upgrade [#360](https://github.com/opencrvs/infrastructure/pull/360) [#13370](https://github.com/opencrvs/opencrvs-core/pull/13370)