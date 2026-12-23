# Mastra Factory on non-prod

[Mastra Factory](https://factory.mastra.ai/) turns GitHub issues into plans and pull requests with coding agents. This folder deploys the self-hosted version to the non-prod cluster at https://factory.opencrvs.dev.

The deployment uses no Mastra platform services:

| Part        | What runs                                                   | File                  |
| ----------- | ----------------------------------------------------------- | --------------------- |
| Server      | `ghcr.io/opencrvs/factory`, built from `opencrvs/factory`   | `factory.yaml`        |
| Database    | Postgres 17 with pgvector                                   | `postgres.yaml`       |
| Network     | Policies that keep the agents away from other cluster pods  | `network-policy.yaml` |
| Sign-in     | WorkOS                                                      | Secret `factory-secrets` |
| GitHub      | A GitHub App that the OpenCRVS organization owns            | Secret `factory-github-app` |
| Slack       | Optional: a Slack app in the OpenCRVS workspace             | Secret `factory-slack` |
| Sandboxes   | Local: the agents run commands inside the Factory pod       | `factory.yaml`        |

Both charts are the generic `opencrvs-addon` chart from `opencrvs-core/charts/opencrvs-addon`. Both pods stay on the node with the label `role: data3`, because their data is in hostPath folders on that node: `/data/factory` and `/data/factory-postgres`.

### Node

The `data3` node is `non-prod-3`. It has the taint `dedicated=data3:NoSchedule`, so Kubernetes starts only pods that tolerate the taint on it. `factory.yaml` and `postgres.yaml` set this toleration. The chart reads `tolerations` from `opencrvs-addon` v2.2.0 published after [opencrvs/opencrvs-core#14581](https://github.com/opencrvs/opencrvs-core/pull/14581). An older chart ignores the value, and the pod cannot start on the node.

The inventory does not set the taint. Ansible applies only the labels, so the taint was set by hand. If you set up the node again, set the taint again:

```bash
kubectl taint nodes non-prod-3 dedicated=data3:NoSchedule
```

### Install Postgres again only after you stop it

The chart replaces a pod with a rolling update: it starts the new pod before it stops the old one. Both Postgres pods use the same data folder on the node, and two Postgres servers on one data folder can damage the database. So stop Postgres before you install `postgres.yaml` again. The install starts the new pod:

```bash
kubectl -n factory scale deployment postgres --replicas=0
kubectl -n factory wait --for=delete pod -l app=postgres --timeout=120s
helm upgrade --install postgres oci://ghcr.io/opencrvs/opencrvs-addon \
  --version v2.2.0 -n factory -f postgres.yaml
```

Factory cannot reach its database while Postgres is stopped.

## Security

The agents run in the same container as the server, as the same user. An agent can read the server's environment, which includes the database password and the GitHub App private key. So:

- Install the GitHub App only on the repositories that Factory must change.
- Let Factory take only issues that maintainers label (for example `AI Friendly`). Do not let it take issues from outside authors without a check.
- `network-policy.yaml` blocks connections from the pod to private addresses, so the agents cannot reach the QA environments. The pod can connect to the public internet, which includes the public address of the Kubernetes API server, and to the API server for the test pods (see "Agent pods").
- The agents can use every right of the service account of the pod. `agent-pods.yaml` gives it its only rights. Do not give it more.
- A person who links a Slack account can start agents from Slack, with the same rights as in the web UI. Install the Slack app only in the OpenCRVS workspace.

## Set up

Do these steps one time. Keep the values that you generate in the team password manager.

### 1. DNS

Add an `A` record for `factory.opencrvs.dev`. Point it to the same public address as `metabase.opencrvs.org`. Traefik gets the TLS certificate from Let's Encrypt when the first request comes in.

### 2. WorkOS

1. In the [WorkOS dashboard](https://dashboard.workos.com), use the production environment.
2. Add `https://factory.opencrvs.dev/auth/callback` as a redirect URI.
3. Make an organization for OpenCRVS, and add the people who use Factory. Factory keeps its data per organization.
4. Copy the API key and the client ID.

### 3. GitHub App

You must be an owner or a GitHub App manager of the `opencrvs` organization.

**With the script (recommended).** `create-github-app.mjs` sends all the settings below to GitHub. You click **Create GitHub App** one time, and the script writes the credentials into the `factory-github-app` secret. It does not print them. Run it on your own computer, from the repository root:

```bash
node environments/non-prod/factory/create-github-app.mjs
```

Open the page that it prints and follow it. The script writes the secret to `~/factory-github-app.secret.json` (mode 600). Apply that file with `kubectl apply -f` after you create the namespace (step 4), and then delete the file. If your `kubectl` can reach the cluster and the namespace exists, use `--apply` to send the secret to the current context directly. Do all of this in one hour, because the code from GitHub stops working after that. `--help` shows the other options.

**By hand.** In the organization settings, open **Developer settings → GitHub Apps → New GitHub App**:

| Setting                 | Value                                                  |
| ----------------------- | ------------------------------------------------------ |
| Homepage URL            | `https://factory.opencrvs.dev`                         |
| Callback URL            | `https://factory.opencrvs.dev/auth/github/callback`    |
| Setup URL               | `https://factory.opencrvs.dev/auth/github/callback`    |
| Webhook URL             | `https://factory.opencrvs.dev/web/github/webhook`      |
| Webhook secret          | Output of `openssl rand -hex 32`                       |
| Repository permissions  | Contents, Issues, Pull requests: read and write. Metadata, Checks, Commit statuses, Actions: read-only. |
| Organization permissions | Projects: read and write (see "Issue status")         |
| Events                  | Issues, Issue comment, Pull request, Pull request review, Pull request review comment |
| Where it can be installed | Only on this account                                 |

Then generate a client secret and a private key. The last command in step 4 makes the secret from them.

Factory's reviews use `gh pr checks`, which needs the read-only access to Checks, Commit statuses and Actions.

After you create the App, install it on `opencrvs/opencrvs-core` only.

Pull requests from the App have a bot as author. Some opencrvs-core workflows skip bot pull requests: the feature environment deploy with E2E (`deploy-to-feature-environment.yml`) and the Claude review (`claude-review.yml`).

### 4. Namespace and secrets

```bash
kubectl create namespace factory
```

The database password goes into two secrets, so make it one time:

```bash
DB_PASSWORD=$(openssl rand -hex 24)

kubectl create secret generic factory-db-credentials \
  --namespace factory \
  --from-literal=POSTGRES_USER=factory \
  --from-literal=POSTGRES_PASSWORD="$DB_PASSWORD"

kubectl create secret generic factory-secrets \
  --namespace factory \
  --from-literal=DATABASE_URL="postgres://factory:${DB_PASSWORD}@postgres.factory.svc.cluster.local:5432/factory" \
  --from-literal=FACTORY_CREDENTIAL_ENCRYPTION_KEY="$(openssl rand -base64 32)" \
  --from-literal=WORKOS_API_KEY=REPLACE_ME \
  --from-literal=WORKOS_CLIENT_ID=REPLACE_ME \
  --from-literal=WORKOS_COOKIE_PASSWORD="$(openssl rand -hex 32)"
```

Keep a backup of `FACTORY_CREDENTIAL_ENCRYPTION_KEY`. Factory uses it to encrypt the model keys and integration secrets in the database. Without the same key, Factory cannot read them.

If you made the GitHub App with the script, apply its file now and skip the next command:

```bash
kubectl apply -f ~/factory-github-app.secret.json && rm ~/factory-github-app.secret.json
```

If you made the GitHub App by hand, use the next command. Factory changes `\n` in `GITHUB_APP_PRIVATE_KEY` to new lines, so the command puts the key on one line:

```bash
kubectl create secret generic factory-github-app \
  --namespace factory \
  --from-literal=GITHUB_APP_ID=REPLACE_ME \
  --from-literal=GITHUB_APP_PRIVATE_KEY="$(awk '{printf "%s\\n", $0}' path/to/private-key.pem)" \
  --from-literal=GITHUB_APP_CLIENT_ID=REPLACE_ME \
  --from-literal=GITHUB_APP_CLIENT_SECRET=REPLACE_ME \
  --from-literal=GITHUB_APP_SLUG=REPLACE_ME \
  --from-literal=GITHUB_APP_WEBHOOK_SECRET=REPLACE_ME
```

`factory.yaml` also reads the `factory-slack` secret. Make it with empty values, and fill them in when you set up [Slack](#slack):

```bash
kubectl create secret generic factory-slack \
  --namespace factory \
  --from-literal=SLACK_BOT_TOKEN= \
  --from-literal=SLACK_SIGNING_SECRET= \
  --from-literal=SLACK_CLIENT_ID= \
  --from-literal=SLACK_CLIENT_SECRET=
```

### 5. Install

Run these commands from this folder:

The rule for the API server in `network-policy.yaml` has the address of the control plane, `10.0.1.3`. Before you apply it, check that this command shows the same address and port `6443`:

```bash
kubectl get endpointslice -n default -l kubernetes.io/service-name=kubernetes \
  -o jsonpath='{range .items[*]}{.endpoints[*].addresses[*]}{" port "}{.ports[*].port}{"\n"}{end}'
```

Then apply:

```bash
kubectl apply -n factory -f network-policy.yaml
kubectl apply -f agent-pods.yaml

helm upgrade --install postgres oci://ghcr.io/opencrvs/opencrvs-addon \
  --version v2.2.0 -n factory -f postgres.yaml

helm upgrade --install factory oci://ghcr.io/opencrvs/opencrvs-addon \
  --version v2.2.0 -n factory -f factory.yaml

kubectl -n factory patch deployment factory --type merge \
  -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
```

The patch makes a restart stop the old pod before the new one starts. Factory expects one server. With a rolling update, both pods resume the same agent runs for about a minute, and the entrypoint of the image deletes the thread locks of the old pod while it still runs. The opencrvs-addon chart has no value for the strategy, so it is a patch. `helm upgrade` keeps it, because the chart does not set the field. A new install needs the patch again.

Factory creates its tables when it starts. Check the start with:

```bash
kubectl -n factory logs deployment/factory -f
```

### 6. First sign-in

1. Open https://factory.opencrvs.dev and sign in with WorkOS.
2. In the onboarding wizard, select `opencrvs/opencrvs-core` and connect a model provider.
3. Open **Settings → Work Intake → GitHub issues**, turn on **Sync GitHub issues** and select the repository.
4. Change the intake rules so that only issues with the `AI Friendly` label get a card.

## Slack

The Slack app is optional. With it:

- People talk to Factory in Slack. A person mentions the app in a channel or a thread, or sends it a direct message, and Factory starts a session for that thread. The session follows the thread, so later replies reach it without a mention.
- Agents can ask the team a question in one channel. Factory posts nothing on its own. A message goes out only when an agent calls the `ask_team_in_slack` tool, and the tool tells the agent to use it only for decisions that block the work. The tool posts once in 24 hours for each issue or pull request, and at most 10 times in 24 hours in total.

A question goes like this:

1. The agent on a card posts the question in the channel. The post links the issue and the session that asked.
2. People talk about it in the thread. When a person mentions the app, Factory starts a new session for the thread. That session gets the earlier messages of the thread.
3. When the people agree, they ask the agent in the thread to send the answer to the session that asked. The agent sends it with `factory_signal_session`, and the session on the card continues.

People can also answer in a comment on the issue or the pull request.

The agent answers only people who linked their Slack account to Factory. Each person does this one time: in Factory, open **Settings → Connections** and click **Connect Slack**. The person must be a member of the Factory organization. Other people can write in the thread, but the agent does not answer them. They see a private "connect your account" message.

Each Slack thread is a full session with its own checkout of the repository. So it uses a run slot and disk space, like a card.

In `opencrvs/factory`, `src/mastra/index.ts` turns on Factory's Slack integration, and `src/mastra/slack-questions.ts` adds the question tool.

### Set up the Slack app

1. Open https://api.slack.com/apps, click **Create New App → From a manifest**, select the OpenCRVS workspace and paste this manifest:

   ```yaml
   display_information:
     name: Factory
     description: Mastra Factory agents for OpenCRVS
   features:
     app_home:
       home_tab_enabled: false
       messages_tab_enabled: true
       messages_tab_read_only_enabled: false
     bot_user:
       display_name: Factory
       always_online: true
     assistant_view:
       assistant_description: Mastra Factory agents for OpenCRVS
   oauth_config:
     redirect_urls:
       - https://factory.opencrvs.dev/connect/slack/oidc/callback
     scopes:
       # "Sign in with Slack", which links a Slack account to a Factory user.
       user:
         - openid
         - profile
       bot:
         - chat:write
         - chat:write.public
         - im:write
         - channels:history
         - channels:read
         - groups:history
         - groups:read
         - im:history
         - im:read
         - mpim:history
         - mpim:read
         - app_mentions:read
         - users:read
         - reactions:write
         - files:read
         - files:write
         - assistant:write
   settings:
     event_subscriptions:
       request_url: https://factory.opencrvs.dev/api/agent-controllers/mastra-code/channels/slack/webhook
       bot_events:
         - app_mention
         - message.channels
         - message.groups
         - message.im
         - message.mpim
     interactivity:
       is_enabled: true
       request_url: https://factory.opencrvs.dev/api/agent-controllers/mastra-code/channels/slack/webhook
     org_deploy_enabled: false
     socket_mode_enabled: false
     token_rotation_enabled: false
   ```

   The bot scopes and events are the defaults of `@mastra/slack`. If Slack refuses `assistant_view`, remove it and the `assistant:write` scope.

   Slack checks the request URL. Factory answers the check only when it runs with the Slack values, so Slack can show an error now. Continue. You check the URL again in step 7.

2. Click **Install to Workspace**. If the workspace needs approval for apps, a Slack admin must approve the request.
3. Make the channel for the questions, and add the app to it: type `/invite @Factory` in the channel. The app must be a member, or it does not see the replies in the thread.
4. Put the app's values in the `factory-slack` secret. You find the bot token in **OAuth & Permissions** (**Bot User OAuth Token**, `xoxb-…`), and the other values in **Basic Information → App Credentials**. The command asks for each value and does not show it. If the secret does not exist, make it first with `kubectl -n factory create secret generic factory-slack`.

   ```bash
   for key in SLACK_BOT_TOKEN SLACK_SIGNING_SECRET SLACK_CLIENT_ID SLACK_CLIENT_SECRET; do
     printf '%s: ' "$key"; IFS= read -rs value; echo
     kubectl -n factory patch secret factory-slack --type merge -p "{\"stringData\":{\"$key\":\"$value\"}}"
   done; unset value
   ```

5. In `factory.yaml`, set `SLACK_QUESTIONS_CHANNEL_ID` to the ID of the channel. Slack shows the ID at the bottom of the channel details. It starts with `C`.
6. Install the chart again ([Set up](#set-up), step 5).
7. In the Slack app settings, open **Event Subscriptions** and click **Retry** next to the request URL. Slack must show **Verified**.
8. Ask each person who uses Factory to connect their Slack account (see above).

To turn Slack off, set `SLACK_BOT_TOKEN` to an empty value and restart the deployment.

## Pull request reviewer

When the build agent opens a pull request, it asks a person to review it. The person is the last one who moved the card on the board or approved a run on it from the card. Usually this is the person who approved the plan and sent the card to Building. Factory does not record who approves a plan in the session chat, so that approval does not count.

The agent calls the tool `request_review_from_approver` from `opencrvs/factory`. The tool finds the person in the card history, not from the agent. It then:

1. adds a line such as `Reviewer: @octocat, who approved the plan in Factory.` to the pull request description. The mention notifies the person.
2. requests a review from the person, as the Factory GitHub App. GitHub accepts this only for a person who has access to the repository.

The tool must know the GitHub login of the person:

- If the person signs in to Factory with GitHub, the tool gets the login from WorkOS.
- For other people, add the WorkOS user ID and the GitHub login to `FACTORY_GITHUB_LOGINS` in `factory.yaml`, for example `user_01ABC=octocat,user_01DEF=hubot`. Use the user ID, not the email address, because this repository is public. The WorkOS dashboard shows the user ID of each user. When the tool does not know a login, the agent writes the user ID in its hand-off.

The agent calls the tool only when the `factory-build` skill tells it to. The skill is in the Factory database, so add this text again after a database reset. In Factory, open **Skills**, then `factory-build`. In **Hand-off**, in the bullet **Open the change request**, after the sentence that ends the body with the session link, add:

```text
Then call `request_review_from_approver` with the change request URL. It mentions the person who approved the work in the description and requests their review. If it does not request the review, put its message in your hand-off.
```

## Issue status

Factory moves the issue of its own work forward on the "OpenCRVS Core" project:

| Status            | When                                                                       |
| ----------------- | -------------------------------------------------------------------------- |
| In Development    | The card of the issue enters the Building phase                            |
| In Code Review    | A Factory pull request that closes the issue opens, or is ready for review |
| Ready for release | That pull request merges                                                   |

A worker in the Factory server (`issue-status.ts` in `opencrvs/factory`) looks for these steps every two minutes. It reads the card history in Factory, and it searches GitHub for the pull requests of the Factory GitHub App. It does not change an issue for a pull request that a person opened. People update the status for their own pull requests.

The worker acts on each step only once. If a person moves the status back, for example after QA, it stays there. The worker also moves an issue only forward: an issue that is already at a later status does not change. After a restart, the worker looks back 15 minutes. It does not see a step from before that.

The worker uses the Factory GitHub App, which has read and write access to the projects of the organization. `FACTORY_ISSUE_PROJECT` in `factory.yaml` names the project, for example `opencrvs/4`. The number is in the URL of the project. Without it, Factory does not change the status of an issue. The status names and the stage id of the Building phase (`execute`) are in `src/mastra/index.ts` in `opencrvs/factory`.

## MCP clients

Factory has an MCP server. With it, Claude, Claude Code, ChatGPT and other MCP clients can read and change cards, start sessions and answer approvals. Each person signs in with their own WorkOS user and gets the same rights as in the web UI. So the person must be a member of the WorkOS organization.

The endpoint is `https://factory.opencrvs.dev/mcp`. Before Factory 0.32.0, the endpoint was `/web/factory/projects/<project id>/mcp`. A client that has the old URL must be connected again with the new URL.

To turn it on:

1. In the WorkOS dashboard, use the environment that the `WORKOS_*` secrets come from. Open **Connect → Configuration**:
   - Turn on **Client ID Metadata Document** and **Dynamic Client Registration**. An MCP client uses one of them to register itself.
   - Add the endpoint URL as a **Resource Indicator**. WorkOS refuses a sign-in for a resource that is not in this list.
2. In `factory.yaml`, set `MASTRA_FACTORY_MCP_AUTHORIZATION_SERVER` to the AuthKit domain of that environment. The AuthKit domain is the host of the WorkOS sign-in page, for example `https://spirited-invention-88-staging.authkit.app`. Without it, Factory does not serve the endpoint.
3. Install the chart again ([Set up](#set-up), step 5). The restart stops the agent sessions that run at that time.

To connect a client:

- **claude.ai and the Claude apps:** open **Settings → Connectors → Add custom connector** and paste the endpoint URL. Then sign in.
- **Claude Code:** run `claude mcp add --transport http factory https://factory.opencrvs.dev/mcp`, and then sign in from `/mcp`.

Factory accepts only an access token that has the endpoint URL as its audience (`aud`). For each request, Factory also asks WorkOS if the user is still a member of the organization. So a person that you remove from the organization loses access at once.

## Agent pods

The agents can run one E2E test many times in a test pod, and read the E2E environment. Root cause uses it to reproduce a flaky test, and Review can use it to check a fix. The tools are in `src/mastra/e2e-pods/` of `opencrvs/factory`:

- `e2e_run_test` starts a Job in the namespace `factory-runs`. The pod downloads opencrvs-core at a commit, installs it as the E2E job of CI does, and runs `npx playwright test <file> --grep <test name> --repeat-each=<n> --retries=0` against `FACTORY_E2E_DOMAIN`. The image is `mcr.microsoft.com/playwright:v1.61.1-noble` (`FACTORY_E2E_IMAGE`).
- `e2e_test_result` reads the state, the counts and the log of the pod.
- `e2e_environment_pods` and `e2e_environment_logs` read the pods and the logs of `opencrvs-e2e` and `opencrvs-deps-e2e`. They cannot change anything.

`agent-pods.yaml` gives the service account of the factory pod these rights and no other:

| Namespace | Rights |
| --- | --- |
| `factory-runs` | Create, read and delete Jobs. Read pods, events and logs. |
| `opencrvs-e2e`, `opencrvs-deps-e2e` | Read pods, events, logs, deployments, stateful sets and replica sets. |

`factory-runs` has limits for the test pods:

- Pod Security `baseline`: no privileged pods and no hostPath volumes. The data of Factory is on a hostPath volume.
- At most 2 pods that run, 4 CPUs and 8 GiB of memory, and no secrets.
- A pod can connect only to DNS and to public addresses.
- A Job stops after 3 hours, and Kubernetes deletes it one day after it ends.

A test pod and the E2E runs of CI use the same environment, and a CI run clears its data. So `e2e_run_test` refuses to start while a CI run uses the environment, and `e2e_test_result` warns when a CI run started during the test. CI does not wait for a test pod, so a CI run that starts during a test can still change the result.

The Factory server reaches the API server through a rule with the address of the control plane in `network-policy.yaml`. When the control plane gets another address or more nodes, the calls of the tools time out. Then run the `kubectl get endpointslice` command of "5. Install", put the addresses in the rule, and apply `network-policy.yaml` again.

To turn the test pods off, remove `FACTORY_E2E_RUNS_NAMESPACE` from `factory.yaml` and restart the deployment. To remove the rights, run `kubectl delete -f agent-pods.yaml`.

## Load and disk

The agents share the node with other workloads, so `factory.yaml` limits them:

- `MASTRACODE_DISPATCH_MAX_IN_FLIGHT` (2) and `MASTRACODE_DISPATCH_MAX_INTERACTIVE_IN_FLIGHT` (1) limit the agent runs that Factory starts at the same time. Some runs continue outside these slots, so the limit is not exact.
- Each session keeps a checkout of the repository in `/data/factory/home/.mastracode/web/sandboxes`, and Factory does not delete it. When the server starts, it deletes each session folder that had no change for `FACTORY_SESSION_MAX_IDLE_DAYS` (7) days. Changes that an agent did not push are lost with the folder.

The cleanup runs only at start. To free disk space, restart the deployment.

## Update

A push to `main` in `opencrvs/factory` publishes a new `latest` image. To use it, restart the deployment:

```bash
kubectl -n factory rollout restart deployment/factory
```

A restart stops the agent sessions that run at that time. With the strategy `Recreate` (see "5. Install"), Factory is down for about a minute. Check the strategy with:

```bash
kubectl -n factory get deployment factory -o jsonpath='{.spec.strategy.type}'
```

## Backups

No backup job covers `/data/factory-postgres`. The database has the cards, sessions, rules and encrypted credentials. To make a backup by hand:

```bash
kubectl -n factory exec deployment/postgres -- pg_dump -U factory factory > factory-$(date +%F).sql
```
