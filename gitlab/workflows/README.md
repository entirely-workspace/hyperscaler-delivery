# Your Censhare workflows and functions, on GitLab

Copy this folder into a new project of yours on gitlab.com. It holds workflows that react to Censhare's events and the
functions they call, and delivers both from GitLab CI to the customer's cells, without a restart. This is a project
of its own, next to your customization's (the kit's `gitlab/example/`). From the `gitlab/workflows/` folder of the
Censhare partner kit v2026.12.28-32fb763d.

<!-- In censhare-hyperscaler this folder has no workflows/ or functions/: build-kit.sh copies them, and .gitignore, in
     from partner-kit/automations/, so the example is kept once. The built kit has them. -->
```
workflows/workflows.json         which workflows, the event that starts each one, its timeout
workflows/<name>.asl.json        each workflow's definition (a Workflow Studio export)
functions/functions.json         which functions, their image, memory, timeout and concurrency
functions/<image>/Dockerfile     each function's image, with its code next to it
.gitlab-ci.yml                   main → dev, test → test; the kit builds the images first
custom/, branding.json           optional: the customer's look, when this is the customer's only repository
```

If the customer has no customization repository, this one may also deliver the customer's look: put classic's
`custom/` folder at the root, with a `branding.json` beside it (`{ "vendor": "<vendor>", "package": "<package>" }`).
Each push then delivers the functions, the workflows, then the branding, once the customer allows `branding` for this
project. If you set `PACKAGE_TYPE` in `.gitlab-ci.yml`, the branding needs a job of its own. That job, the files and
their limits are in `REFERENCE.md`, "custom/ (branding)".

`workflows/example` and `functions/hello` are placeholders, so the first push delivers: the example workflow calls
`hello`, and only a `custom.example` event starts it, which nothing sends. Replace them with your own.
`.gitlab-ci.yml` includes the kit's template at `v1`, `gitlab/deliver.gitlab-ci.yml`, and extends its
`.censhare-deliver-functions` job, which needs a runner that can run GitLab's `docker:dind` service: gitlab.com's
own can. GitLab self-managed is not supported yet: mirror the project to gitlab.com or GitHub (`GUIDE.md`, "Ways in").

## 1. Make it yours
- In `workflows/workflows.json` and `functions/functions.json`, set `vendor` to the vendor id Censhare gave you and
  `package` to your package's name.
- A **function** is a Lambda container image, in any language, built for linux/arm64. Give it a folder
  `functions/<image>/` with its code and a `Dockerfile` from one of AWS's Lambda base images on `public.ecr.aws`
  (`public.ecr.aws/lambda/python`, `…/java`, `…/nodejs`), and an entry in `functions/functions.json` whose `image` is
  the folder's name: lower case letters, digits, `.`, `_` and `-`. What the images need that a commit doesn't hold (a
  Java build) goes in `functions/build.sh`, which runs first.
- A **workflow** calls a function by name: `"FunctionName": "${function:<name>}"` in a `Task` state
  (see `workflows/example.asl.json`). The cell fills in the function when it deploys the workflow.
- **No functions?** Delete `functions/`, replace the example workflow with your own (it calls `${function:hello}`,
  which the check then refuses), and have both jobs extend `.censhare-deliver` instead (keep their
  `before_script`, with `!reference [.censhare-deliver, before_script]`): it needs no Docker, so no `docker:dind`
  runner, and is faster.

Every field is in `REFERENCE.md` of the kit.

## 2. Set the variables
The customer gives you these values when they delegate your project, and must allow workflows and functions for it.
Set them in **Settings → CI/CD → Variables**. None of them is a secret, and no key is stored: GitLab's OIDC token
proves which project and branch is delivering. Leave them **unprotected** unless the branch is protected: a protected
variable is empty on any other branch.

| Variable | Value | Needed |
|---|---|---|
| `CENSHARE_CUSTOMER` | the customer id | always |
| `CENSHARE_PACKAGES_BUCKET` | the package store | always |
| `CENSHARE_PUBLISHER_ROLE` | the publisher role for `main` | always |
| `CENSHARE_PUBLISHER_ROLE_TEST` | the publisher role for `test` | if the customer delegated test to you |

Optional: `CENSHARE_REGION` (`eu-central-1`). Don't set `CENSHARE_STAGE`: each job sets it (`dev` or `test`). Set the
others before your first push: the first push delivers.

## 3. Push
| Branch | Job | Delivers to |
|---|---|---|
| `main` | `deliver-dev` | dev |
| `test` | `deliver-test` | test, if the customer delegated test to you |

Each push builds the images, then delivers the functions first and the workflows that call them second. Prod is
never delivered by a pipeline: the customer approves what test accepted.

## 4. Read the job
Open **Build → Pipelines** and the job of your branch. A green job means both were stored and the cell deployed them,
`dev: activated (build SUCCEEDED)` for each. Workflows start on Censhare's events, which are off on a new cell: the
customer switches on the Event Forwarder in the Admin Client.

## 5. When the job is red
The reason is in the job's log:
- **`Docker did not answer`**: the runner can't run the `docker:dind` service. Use gitlab.com's runners, or a
  privileged one.
- **`Could not register QEMU for linux/arm64 on this <arch> runner`**: an x86 runner that isn't privileged can't build
  for linux/arm64. Use an arm64 runner (`tags: [saas-linux-small-arm64]`) or a privileged one.
- **`there is no functions/<image>/Dockerfile to build it from`**: an `image` in `functions.json` has no folder of that
  name, or the folder has no `Dockerfile`.
- **`could not be built from functions/<image>`**: Docker's own error is just above it.
- **A workflow names a function `functions.json` doesn't list**: add the function, or fix the name.
- **`Set the CI/CD variable …`**: that branch's role variable is missing, or protected and so empty on this branch.
- **`Not authorized to perform sts:AssumeRoleWithWebIdentity`**: this project or branch isn't the one the customer
  delegated, or the variable holds another branch's role.

Check before you push, with no AWS. `validate.sh` checks one kind at a time: the workflows by default here, and the
functions with `PACKAGE_TYPE=functions`, which needs Docker with the image built for linux/arm64:

```sh
git clone --depth 1 --branch v1 https://github.com/entirely-workspace/hyperscaler-delivery.git /tmp/censhare-kit
python3 -m unittest discover -s functions/hello
docker buildx build --platform linux/arm64 --provenance=false --sbom=false --load -t hello functions/hello
bash /tmp/censhare-kit/bin/validate.sh .
PACKAGE_TYPE=functions bash /tmp/censhare-kit/bin/validate.sh .
```

Everything else, from promotion to rollback, is in `GUIDE.md` of the kit.

## Which kit release
Your pipeline names the kit as `v1`. Censhare moves `v1` to each new kit release once it has
delivered on Censhare's own cells for a few days, so fixes reach you with no edit, and a release that goes wrong is
taken back for everyone at once. Each run's log names the release it used, in its first line
(`censhare delivery kit v...`). To stay on one release, write it instead of `v1` (this kit is
`v2026.12.28-32fb763d`; a commit works too): moving on is then yours to do. A kit that needs something of you, such as a new
variable or a new package format, comes under a new tag (`v2`), never under `v1`, and Censhare tells you.
