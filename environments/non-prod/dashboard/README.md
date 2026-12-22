# OpenCRVS dev dashboard on non-prod

The dashboard shows the health of our automations and environments, at https://dashboard.opencrvs.dev. Only members of the OpenCRVS organization in WorkOS can open it. This folder deploys it to the non-prod cluster with the generic `opencrvs-addon` chart, like [Factory](../factory).

It keeps no data. After a restart, it reads everything from GitHub again, which takes less than a minute.

## Set up

Do these steps one time. Keep the values in the team password manager.

### 1. DNS

Add an `A` record for `dashboard.opencrvs.dev`. Point it to the same public address as `factory.opencrvs.dev`. Traefik gets the TLS certificate from Let's Encrypt.

### 2. WorkOS

1. Make an application for the dashboard in the WorkOS environment that Factory uses.
2. Add `https://dashboard.opencrvs.dev/auth/callback` as a redirect URI.
3. Copy the API key, the client ID and the ID of the OpenCRVS organization.

### 3. GitHub App

Make a GitHub App in the `opencrvs` organization, without a webhook. Its repository permissions are Actions, Issues and Pull requests, all read-only. Install it on the private repositories that the dashboard reads. Then generate a private key.

### 4. Namespace and secrets

```bash
kubectl create namespace dashboard

kubectl create secret generic dashboard-secrets \
  --namespace dashboard \
  --from-literal=WORKOS_API_KEY=REPLACE_ME \
  --from-literal=WORKOS_CLIENT_ID=REPLACE_ME \
  --from-literal=WORKOS_ORGANIZATION_ID=REPLACE_ME \
  --from-literal=COOKIE_SECRET="$(openssl rand -hex 32)" \
  --from-literal=GITHUB_APP_ID=REPLACE_ME \
  --from-literal=GITHUB_APP_INSTALLATION_ID=REPLACE_ME \
  --from-file=GITHUB_APP_PRIVATE_KEY=path/to/private-key.pem
```

The image is private. To download it, the cluster needs a GitHub token that has only the `read:packages` scope:

```bash
kubectl create secret docker-registry ghcr-pull \
  --namespace dashboard \
  --docker-server=ghcr.io \
  --docker-username=REPLACE_ME \
  --docker-password=REPLACE_ME
```

### 5. Install

Run this command from this folder:

```bash
helm upgrade --install dashboard oci://ghcr.io/opencrvs/opencrvs-addon \
  --version v2.2.0 -n dashboard -f dashboard.yaml
```

Check the start with:

```bash
kubectl -n dashboard logs deployment/dashboard -f
```

## Update

The dashboard repository publishes a new image on each push to `main`, with the short commit SHA as its tag. To use it, change `image.tag` in `dashboard.yaml` and run the install command again.

The server signs the session cookies with `COOKIE_SECRET`. Change it to sign everyone out.

The token in `ghcr-pull` expires. Without a valid token, the running pod stays up, but the cluster cannot download a new image. To replace the token, delete the secret and create it again with the command in step 4:

```bash
kubectl -n dashboard delete secret ghcr-pull
```
