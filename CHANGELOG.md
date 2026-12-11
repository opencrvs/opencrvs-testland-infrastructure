# Changelog

## 2.1.5

### Improvements

- Add an alert when a server needs a restart

## 2.1.4

### Bug fixes

- The repository now uses pnpm throughout. `package.json` already required pnpm, so `yarn` and `yarn environment:init` failed, but the repository still shipped a `yarn.lock` and the docs said to use yarn. `yarn.lock` is replaced by `pnpm-lock.yaml` with the same dependency versions, and the docs now say `pnpm install` and `pnpm environment:init`.

## 2.1.3

## 2.1.2

### Bug fixes

- The GitHub to Kubernetes environment sync no longer prints secret manifests to the workflow log [#409](https://github.com/opencrvs/infrastructure/pull/409)

## 2.1.1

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