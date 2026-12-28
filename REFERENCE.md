# Reference

The fields, variables and commands of the Censhare HyperScaler partner kit, in one place. How to start is in
[README.md](README.md); how delivery works, from dev to prod and back, in [GUIDE.md](GUIDE.md).

## customization.json
The package: who it is, where its files are, and the folders it owns.

```json
{
  "vendor": "acme",
  "package": "acme-custom",
  "source": "censhare-Custom/censhare-Server",
  "owns": ["app/modules/acme", "app/masterdata"],
  "censhareVersion": ">=2026.2",
  "hyperscalerContract": 1,
  "activation": "boot",
  "touchesMasterdata": true,
  "arch": "any"
}
```

| Field | What it is |
|---|---|
| `vendor` | Your vendor id from censhare: lower-case letters, digits, `-` and `_`. |
| `package` | Your package's name. |
| `source` | The folder with your files, usually `censhare-Custom/censhare-Server`. |
| `owns` | The folders under `source` the package owns. Only their files are delivered, and the cell makes each one match your commit exactly, deleting files you deleted. |
| `excludes` | Paths inside an owned folder that are not delivered. |
| `censhareVersion` | The Censhare versions the package runs on, such as `>=2026.2`. |
| `hyperscalerContract` | The delivery contract, `1`. |
| `activation` | `boot` (at the next restart) or `refresh`: the cell installs it live and an admin clicks **Activate** on the Deployments tab, no restart (see the guide, "When it takes effect", for when it still waits for a boot). `refresh` is refused if the package has jars, `.ts` or `.scss`. With `touchesMasterdata`, test and production cells still wait for a boot. |
| `touchesMasterdata` | `true` if the package carries masterdata: masterdata can't be rolled back by files, so it must be declared. With `refresh`, Activate imports it on dev cells; test and production cells import it at the next boot. |
| `arch` | `any`, or `arm64` if it has native code: the cells run linux/arm64. |
| `requiresServices` | Censhare services the package needs. |
| `replaces` | For each Censhare asset a variant of yours replaces, the checksum of the asset it was made from. |
| `parameters`, `secrets` | Values that differ per cell, which the customer sets (below). |
| `settings` | Server settings the package can't own as files. |
| `client` | Not in a partner's package: the cell refuses it. The web client's and the login page's look is a package of its own (`custom/`, below). |

**What a package may own.** A folder of its own, such as `app/modules/acme` or `app/web/src/acme-dam`, and
`app/masterdata` or `app/assets` as a whole. Not `app` or `app/modules` themselves (too broad), not `app/config` or
`app/services` (the cell generates them), and no folder another package on the cell owns. `bin/validate.sh` tells you.

### ExifTool configuration and metadata mapping
Custom XMP namespaces, and metadata read from files on import and written back on export and download. On Classic the
ExifTool configuration sat on the server or the Service Client; here it comes from your package:

| What | Where in `source` | Owns |
|---|---|---|
| ExifTool configuration (custom namespaces and tags) | `app/tools/exiftool/.ExifTool_config` | `app/tools/exiftool` |
| Read mapping, file to features (import) | `app/modules/asset/metadata-mapping.js` | `app/modules/asset` |
| Write mapping, features to file (export and download) | `app/modules/asset/metadata-setter.js` | `app/modules/asset` |

- **The configuration** is ExifTool's own format (Perl), the same file as on Classic. At every boot the cell links the
  server's `~/.ExifTool_config` to it, so every ExifTool run on the cell uses it. The boot log says
  `exiftool config: ... loaded by ExifTool <version>`. A file that does not load (a Perl error, or one that prints
  anything) is not used: the boot log has `exiftool config: ERROR` with ExifTool's message, and the cell runs as if
  you had shipped none until a fixed one is published and the server restarts. Check yours with
  `EXIFTOOL_HOME=<folder with the file> exiftool -ver` (the version and nothing else).
- **The two mapping files** replace Censhare's: start from the ones of your Censhare version and add your tags. Tag names
  are ExifTool's: `XMP-<prefix>:<Tag>`, and `XMP-<prefix>:<Tag>/rdf:Bag/rdf:li` for a list in `metadata-mapping.js`.
  A feature of your own is masterdata (`app/masterdata`, `touchesMasterdata`).
- **Without the configuration** ExifTool still reads a custom tag on import, but cannot write it: export and download
  leave it out.
- **When it is used:** import (every way a file comes in: the app's Upload page, SFTP, the MCP server's uploads,
  shared folders and the web client; a file ExifTool cannot read is imported without its metadata and the server logs
  `Can't extract image attributes of asset`), a new master version, Censhare's export, and **Download** in the
  HyperScaler app, which asks the server to write the asset's values into a copy of the file. The stored file is not
  changed when a feature changes. The setter writes pictures only (JPEG, PNG, TIFF, GIF, Photoshop); other files
  download as stored. The app's Download follows Censhare's own list of those types: a setter of yours that writes into
  more types does so on Censhare's export, not on the app's Download.
- **A new master version maps again, and replaces the mapped values:** the product's mapping first clears every feature
  it sets, so a value a user edited on the asset takes the new file's value, or none if the file has no such tag. That
  is Classic's behaviour. Keep a value that users maintain in a feature your mapping does not set.
- **Do not map a file's metadata onto the asset's name** (`@name`): an upload of a file whose name is already an asset
  finds that asset by name for its new version, and a renamed asset is not found.
- Example: [examples/exiftool](examples/exiftool/README.md).

**Only committed files are delivered**, and only the tip of the branch: a re-run or a late run of an older push ends
green and delivers nothing, since a newer push is on its way.

### Values that differ per cell
A value that differs between dev, test and prod (an SAP URL, a host) is never in your files: name it, and the customer
sets it on each cell. Leave the attribute out of the file; the cell fills it in. A password or token is a secret
(`secrets`, the same shape), never a value.
```json
"parameters": [ { "name": "sap-url", "file": "app/modules/acme/sap/aa-acme-sap.xml", "attribute": "sap-url" } ]
```
`attribute` sets an attribute of the first `<config>` in that file (an XSL reads `$config/config/@sap-url`); `path`
instead, such as `"/mail/account/property[@key='mail.smtp.host']/@value"`, sets another element's. For a Censhare
service's configuration, such as the mail service's SMTP host, name `"service": "mail"` and a `path` instead of a
file: only the paths Censhare lists for the edition are taken. A version naming a value the cell doesn't have yet is
refused, and the cell keeps what it runs: ask the customer to set it first. A cell whose edition can't set parameters
refuses a package that names them, and the run says why.

## workflows/workflows.json
A customer's automations repository delivers its workflows (the kit's `automations/`). The package is the
`workflows/` folder, checked with the same rules as the cell's deploy:
```json
{ "version": 1, "vendor": "acme", "package": "acme-automations",
  "flows": [{ "name": "new-picture", "definition": "new-picture.asl.json",
              "trigger": { "source": "censhare.server", "event": "asset.created" }, "timeoutMinutes": 5 }] }
```
The customer must allow workflows for your repository; without it the package is stored and its activation is refused
with `AccessDenied`. It takes longer than a customization, so the wait is 40 minutes unless you set it.

| Field | What it is |
|---|---|
| `version` | `1`. |
| `vendor`, `package` | Required: your vendor id and the package's name, lower-case letters, digits, `-` and `_`, starting with a letter or digit. The kit refuses a file without them. |
| `flows` | The workflows, 1 to 20. |

Each flow:

| Field | What it is |
|---|---|
| `name` | 2 to 40 lower-case letters, digits or `-`, starting with a letter; once per file. Not ending in `-release`, `-failed`, `-dlq` or `-start`, which the deploy uses. A cell with a long name allows fewer than 40 characters (its resources' names include the cell's), and refuses a longer name at its deploy. |
| `description` | Text, at most 256 characters. Optional. |
| `definition` | `<file>.asl.json`, a file in `workflows/` (any name of lower-case letters, digits and `-`, not necessarily the flow's): the state machine as Workflow Studio exports it, JSONPath. A task calls a function as `"FunctionName": "${function:<name>}"`, one listed in `functions/functions.json`. |
| `trigger` | What starts it: an event or a webhook (below). |
| `timeoutMinutes` | How long a run may take in all, 1 to 525600 (a year). Default 15. |
| `dedupe` | Optional: start once per key. `by` lists 1 to 4 of the event's members (`"id"` or `"detail.<member>"`); `days`, 1 to 365, is how long a key is remembered (left out: for good). For example `{ "by": ["detail.assetId"], "days": 7 }`. |
| `secrets` | Optional: 1 to 10 of the cell's secrets its HTTP tasks call an outside service with, as `"Authentication": { "ConnectionArn": "${secret:crm-api-key}" }` and a fixed `https://<host>/<path>`, the host in lower case (only the path may come from the run, through `States.Format`). The customer's admins add each secret in the Solution Console as an API key, basic auth or OAuth client, with the hosts it may go to; the cell refuses a host they didn't allow. Never set `Authorization`, `Cookie`, `Proxy-Authorization` or the API key's header yourself: the secret's connection signs the call. A plain-value secret is for functions only. |

`trigger`, an event:

| Field | What it is |
|---|---|
| `source` | `censhare.server`, Censhare's event catalogue ([EVENTS.md](EVENTS.md)); or `censhare.hyperscaler`, the indexing pipeline's events. Default `censhare.hyperscaler`. |
| `event` | From `censhare.server`: `asset.created`, `asset.changed`, `asset.deleted`, `workflow.step-changed`, `workflow.state-changed`, `workflow.assignee-changed`, `relation.created`, `relation.deleted`, `masterdata.changed`, or `custom.<name>`. From `censhare.hyperscaler`: `asset.created`, `asset.preview-ready`, `hotfolder.imported`, `hotfolder.failed`, `hotfolder.duplicate`. |
| `filter` | `censhare.server` only. The event's detail members and the values each may have: a value is exactly that text or number, or `{ "prefix": "..." }` for any text starting with it. For example `{ "type": ["picture."], "domain": [{ "prefix": "root.media." }] }`; at most 50 values per member. Values of `type`, `domain` and `domain2` end with a dot, as Censhare's do, and `type` is lower case: `"picture"` and `"Picture."` are refused. The members each event has are in [EVENTS.md](EVENTS.md). |
| `includeOwnWrites` | `censhare.server` only. `true` also starts it on changes the workflows' own login made, which are left out by default. Needed, as `true`, for a flow that calls Censhare on `asset.deleted`, `relation.created`, `relation.deleted` or `masterdata.changed`: those events don't say who made the change. |

`trigger`, a webhook, for a partner's system to call:

| Field | What it is |
|---|---|
| `type` | `"webhook"`. |
| `path` | `/solution/hooks/<route>`: lower-case letters, digits and `-`, any name; one flow or function per path. |
| `auth` | `"hmac"` (the default), signed with a secret the customer's admin sets in the Solution Console; or `"jwt"`, a token from the partner's own sign-in. |
| `issuer`, `audience`, `scope` | With `"jwt"`: the issuer as its tokens name it (an https URL), what the tokens are for (their `aud`), and optionally one scope the token must carry. |

## functions/functions.json
**Deliver these functions**: a package of its own, next to the workflows that call them.
```json
{ "version": 1, "vendor": "acme", "package": "acme-automations",
  "functions": [{ "name": "hello", "image": "hello", "memoryMb": 512, "timeoutSeconds": 10, "concurrency": 1 }] }
```

| Field | What it is |
|---|---|
| `version` | `1`. |
| `vendor`, `package` | Required, as in `workflows.json`. |
| `functions` | The functions, 1 to 50. Their `concurrency` together is at most 50 per cell. |

Each function:

| Field | What it is |
|---|---|
| `name` | 2 to 40 lower-case letters, digits or `-`, starting with a letter; once per file. Workflows call it by this name. |
| `image` | Required: its image, a folder of yours or a registry image by digest (the bullets below). The kit delivers functions as container images only. |
| `command` | Optional, with `image` only: the image's handler, a list of 1 to 10 strings, for example `["app.handler"]`. Left out: the image's own `CMD`. |
| `description` | Text, at most 256 characters. Optional. |
| `memoryMb` | 512 to 10240. Default 1024. |
| `timeoutSeconds` | 3 to 29. Default 29. |
| `concurrency` | Required: the most calls it runs at once, 1 to 20, reserved for it. At least 2 with an `event` or `schedule` trigger. |
| `rateLimit` | Accepted, 1 to 50 (default 10), but not applied: the cell's functions share one HTTP route. `concurrency` is what limits calls. |
| `environment` | `{ "NAME": "value" }`: upper-case names, string values, at most 2 KB together. Names starting `AWS_`, `LAMBDA_`, `CENSHARE_FUNCTION_` or `_` are refused, and so are the platform's own: `MAIN_CLASS`, `SPRING_CLOUD_FUNCTION_DEFINITION`, `CENSHARE_BASE_URL`, `JAVA_TOOL_OPTIONS`, `JAVA_HOME`, `LANG`, `PATH`, `TZ` and `CENSHARE_AI_MODEL_ARN`. |
| `triggers` | What starts it (below). Left out: only workflows call it. |
| `ai` | Optional, with `image` only: `"describe"`, it may call the cell's vision model (below). |

`triggers`, a list; each one:

| `type` | Fields | What starts it |
|---|---|---|
| `http` | `path`: `/solution/functions/<route>`, any lower-case route, not necessarily the function's name; one function per path | A POST to that path on the cell. |
| `event` | `detailTypes`: 1 to 10 of Censhare's events, as a workflow's `event` from `censhare.server`; `filter`, as a workflow's, where every member it names must be in each of the listed events, with the same type; `includeOwnWrites`, `true` to also start on the workflows' login's own changes, and required as `true` whenever `detailTypes` include `asset.deleted`, `relation.created`, `relation.deleted` or `masterdata.changed` (whatever the function calls: those events don't say who made the change) | Censhare's events. One `event` trigger per function: list several events in it. |
| `schedule` | `cron`: six fields, minutes hours day-of-month month day-of-week year, one of the two days `?` (for example `"0 2 * * ? *"`, every night at 2); `timezone`: an IANA zone such as `"Europe/Berlin"` | A schedule, up to 5 per function. |
| `webhook` | As a workflow's webhook trigger | A partner's system. One per function. |

A function with an `event` or `schedule` trigger may not have a name ending in `-dlq`.

- `image` is a folder `functions/<image>/` with a `Dockerfile` (lower case letters, digits, `.`, `_` and `-`). With
  `BUILD_IMAGES=yes` in the job's environment the kit builds each one as a single linux/arm64 image
  (`docker buildx build --platform linux/arm64 --provenance=false --sbom=false --load`, so Docker with buildx), as the
  kit's GitHub `automations/` workflow, the GitLab template's `.censhare-deliver-functions` and the CodeCommit build
  with functions on do; otherwise your CI builds it before the kit's step, tagged with that name. Or `image` is a
  registry image by digest, `<registry>/<name>@sha256:...`, which the kit pulls (sign in to that registry first).
- Use one of AWS's Lambda base images on `public.ecr.aws`, and build with `--provenance=false`: Lambda runs a single
  image, at most 10 GB, and ECR's scan must be able to read it.
- `functions/build.sh`, if there is one, runs first: what the images need that a commit doesn't hold (a Java build).
- With `workflows/` next to it, one run delivers the functions first, then the workflows. To remove a function a
  workflow calls, push the workflows without the call first, then remove the function.
- The customer must allow functions for your repository (allowing workflows doesn't).
- `"ai": "describe"` on a function lets it call the cell's vision model, the one the cell describes images with,
  through Bedrock (`InvokeModel`, `Converse` and their streaming forms), and nothing else of Bedrock. Pass
  `CENSHARE_AI_MODEL_ARN` from its environment as the model id; don't name a model yourself. The calls are billed to
  the cell. A function without `"ai"` has no Bedrock access. Only functions delivered as images can ask.
- `"secrets": ["crm-api-key"]` on a function names the cell's secrets it reads (an API key, a password, a certificate),
  up to 10 names. The value is never in the repository: the customer's admins add it on each cell in the Solution Console
  (Environment values, "Secrets"). The function gets `CENSHARE_FUNCTION_SECRETS`, a JSON object of each name to its full
  name, and reads the value with Secrets Manager's `GetSecretValue`. A plain value is what the admin typed; a guided one
  is JSON: `{"kind":"api-key","header","value"}`, `{"kind":"basic","username","password"}` or
  `{"kind":"oauth-client","tokenUrl","clientId","clientSecret","scope"?}`. Until it's added, the read finds no secret
  (`ResourceNotFoundException`); for a few seconds after a delete it gets `InvalidRequestException` instead.
  Read it per call (or cache it a few minutes), so a new value needs no delivery. Only functions delivered as images can
  name secrets.

`PACKAGE_TYPE` says which kind a run checks or delivers: `censhare-custom`, `workflows`, `functions` or `branding`. A
repository with both `customization.json` and `workflows/workflows.json` must set it. In an automations repository,
`validate.sh` checks the workflows by default; check the functions with `PACKAGE_TYPE=functions` (the pipeline delivers
both). A customization with a `custom/` beside it delivers the customization, then the branding; check the branding
with `PACKAGE_TYPE=branding`. A pipeline that sets `PACKAGE_TYPE` delivers that kind only: give each other kind, the
branding too, a step of its own (below).

## custom/ (branding)
**Deliver the customer's look**: the web client's colours and logos and the login page, as a package of its own.

```
custom/<name>.json                        the web client branding
custom/assets/images/logo_<name>.png      its logo for the light theme, PNG
custom/assets/images/logo_<name>_dark.png and for the dark theme
custom/login/                             optional: the login page (below)
```

- **Where.** Beside the folder `customization.json`'s `source` names, as in classic's censhare-Custom: with
  `"source": "censhare-Custom/censhare-Server"`, in `censhare-Custom/custom/`. A repository with no customization has
  `custom/` at its root and a `branding.json` beside it: `{ "vendor": "<vendor>", "package": "<package>" }`, optionally
  with `"branding": "<name>.json"`, the branding's file. That repository may hold nothing else, or be your automations
  repository (`workflows/`, `functions/`): each push then delivers the functions, the workflows, then the branding,
  and a failed functions or workflows delivery stops the branding.
- **Exactly these files.** `<name>.json` is a copy of the client's `censhare.json` with one branding besides
  `censhare5` in `release.brandings`, named by letters and digits, with `color20` to `color23` and their `_dark` versions
  as `#rgb` or `#rrggbb`. `login/` may hold `background`, `logo`, `form-background`, `header-logo` and `footer-logo`
  (each also `_dark`) as PNG, JPEG or SVG, `favicon.ico` or `favicon.svg`, and `login.json`: `mode` (`light`, `dark`,
  `auto`), `form` (`horizontal` `left`, `center` or `right`; `vertical` `top`, `center` or `bottom`; `cornerRadius` 0 to
  20), `spacing` (`compact`, `regular`), and `color20`, `color21` and their `_dark` over the web client's. Any other
  file under `custom/` is refused with its path, never left out.
- **Limits.** Images are checked by their content, not their name. An SVG is a plain image: only the elements a logo
  is drawn with (shapes, text, gradients, patterns, clip paths, masks, filters, inline PNG, JPEG or GIF images), links
  only inside the image (`#id`), and no script, event handler, entity, animation, `url()` to anything outside it, CSS
  escape or `@import`, `xml:base` or processing instruction; an editor's metadata may stay. The cell runs the same
  check again. At most 32 files, each at most 2000 KB; a login image at most 750 KB, all of them together about
  1.4 MB, and a form logo between 1:1 and 4:1. Symbolic links and credentials are refused.
- **Who.** The customer must allow `branding` for your repository (`"types"` in its delegation). One delegation per
  customer may: one cell has one look. Without it, a push delivers the customization and says `custom/ is not
  delivered`.
- **When it takes effect.** The cell records the branding at once and answers `branding <12 hex digits> stored; …`; the
  web client and the login page take it at the cell's next deploy or release, and every release after keeps it. A cell
  whose web client Censhare builds from the customer's frontend source refuses it: that branding is delivered with the
  frontend source.
- **Removing it.** A push without `custom/` removes nothing. Ask Censhare to remove a branding from a cell.

**When your pipeline sets `PACKAGE_TYPE`**, as a repository with both `customization.json` and
`workflows/workflows.json` must, add the branding after the step that delivers the customization. A pipeline that does
not set `PACKAGE_TYPE` needs none of this: it delivers the branding by itself.

- **Not before the customer allows `branding`** for your repository (Who, above). Until then this step fails the run:
  it asks for the branding, so it is not skipped with `custom/ is not delivered`.
- **In the same push as `custom/`**: without the folder, it fails. If your workflow has a `paths` filter, add your
  `custom/` folder to it.

On GitHub, a second step: copy the whole `with:` of the first one, its `working-directory` too if it has one, and set
only `PACKAGE_TYPE` differently. For the kit's `deliver.yml`:

```yaml
      - uses: entirely-workspace/hyperscaler-delivery@v1
        with:
          customer: ${{ vars.CENSHARE_CUSTOMER }}
          packages-bucket: ${{ vars.CENSHARE_PACKAGES_BUCKET }}
          publisher-role: ${{ github.ref_name == 'test' && vars.CENSHARE_PUBLISHER_ROLE_TEST || vars.CENSHARE_PUBLISHER_ROLE }}
          stage: ${{ github.ref_name == 'test' && 'test' || 'dev' }}
          activate: ${{ inputs.activate || 'next-boot' }}
          reason: ${{ inputs.reason }}
        env:
          PACKAGE_TYPE: branding
```

On GitLab, a second job for each stage, which waits for the first: `deliver-dev` and `deliver-test`, named as in the
kit's `gitlab/example/.gitlab-ci.yml`. The example's jobs set no `PACKAGE_TYPE`; yours need
`PACKAGE_TYPE: censhare-custom` in their own `variables`, or they deliver the branding too. The `timeout` is above the
60 minutes a branding may take, which is also gitlab.com's default for a job:

```yaml
deliver-dev-branding:
  extends: deliver-dev
  needs: [deliver-dev]
  variables: { CENSHARE_STAGE: dev, PACKAGE_TYPE: branding }
  timeout: 2h

deliver-test-branding:
  extends: deliver-test
  needs: [deliver-test]
  variables: { CENSHARE_STAGE: test, PACKAGE_TYPE: branding }
  timeout: 2h
```

Set `PACKAGE_TYPE` in the jobs only, never as a CI/CD variable of the project: that one would win over the jobs', and
every job would deliver the same kind.

A run's sign-in lasts an hour, whatever its `timeout`. If the cell takes longer to answer, the run ends red but the cell
goes on: its answer is in the Solution Console's Deployments tab.

## Variables
Every variable the examples' pipelines read, with the values the customer gives you. On GitHub they are repository
variables (Settings → Secrets and variables → Actions → Variables); on GitLab, CI/CD variables (Settings → CI/CD →
Variables), unprotected unless the branch is protected. None of them is a secret: your CI's OIDC token proves which
repository and branch is delivering, and no key is stored.

| Variable | Value | Needed |
|---|---|---|
| `CENSHARE_CUSTOMER` | The customer id. | always |
| `CENSHARE_PACKAGES_BUCKET` | The customer's package store. | always |
| `CENSHARE_PUBLISHER_ROLE` | The publisher role for `main`. Each delegated branch has its own role, which trusts that branch only. | always |
| `CENSHARE_PUBLISHER_ROLE_TEST` | The publisher role for `test`. | if test is delegated to you |
| `CENSHARE_DEV_CELLS_ROLE` | The role of the customer's delegation to their extra dev cells. | if they are delegated to you |
| `CENSHARE_STAGE` | GitLab: `dev` or `test`. Each job of the example sets it: don't set it on the project, which would win. | set by the jobs |
| `CENSHARE_ACTIVATE` | GitLab: `next-boot` (default) or `now`. | optional |
| `CENSHARE_REASON` | GitLab: why now. Needed with `now`, and kept in the cell's record. | with `now` |
| `CENSHARE_REGION` | GitLab: the package store's region, `eu-central-1` by default. | optional |
| `CENSHARE_DOCKER_WAIT_SECONDS` | GitLab functions job: how long it waits for Docker (the `docker:dind` service) to answer, `60` by default. | optional |
| `CENSHARE_BINFMT_IMAGE` | GitLab functions job: the image that registers QEMU for linux/arm64 on an x86 runner. Set it only to use your own copy. | optional |

CodeCommit has no variables of yours: the customer's CodeBuild has them.

## The GitHub Action
`entirely-workspace/hyperscaler-delivery@v1`, with `permissions: { id-token: write, contents: read }`. `v1` is the kit
release Censhare has moved it to, once that release delivered on Censhare's own cells; to stay on one release, name it
(`@v2026.12.16-41ee7667`) or a commit instead. A kit that needs something of you comes as `v2`, never as `v1`. Each
run's first line names the release that ran (`censhare delivery kit v...`).

| Input | What it is |
|---|---|
| `customer`, `packages-bucket`, `publisher-role` | Required: the variables above. |
| `stage` | `dev` (default) or `test`, as delegated. |
| `activate` | `next-boot` (default) or `now`, which needs `reason`. |
| `reason` | Why now; kept in the cell's record. |
| `region` | The package store's region, `eu-central-1` by default. |
| `working-directory` | The folder with `customization.json`, `.` by default. |
| `wait-minutes` | How long to wait for the cell's answer: 20 minutes for a customization, 40 for workflows or functions, 60 for a branding. |
| `dev-cells` | `true`: deliver to the extra dev cells that follow this branch, never to a stage. |

The job fails when the cell refuses the package, with the cell's reason. GitHub's own runners have everything it
needs; a self-hosted runner needs bash, git, jq, python3, Node (for workflows) and the AWS CLI.

## The GitLab template
`gitlab/deliver.gitlab-ci.yml` of the kit, included by URL at `v1` (or at one release) and extended by your jobs
(the kit's `gitlab/example/.gitlab-ci.yml`): `.censhare-deliver` for a stage, `.censhare-deliver-dev-cells` for the extra dev
cells, both without Docker, for customizations and workflows; `.censhare-deliver-functions` for an automations project
with functions (the kit's `gitlab/workflows/.gitlab-ci.yml`). That one runs in Docker's own image (from ECR Public) with GitLab's `docker:dind` service over TLS, sets
`BUILD_IMAGES=yes`, registers QEMU on an x86 runner to build for linux/arm64 (`CENSHARE_BINFMT_IMAGE`), and waits up to
`CENSHARE_DOCKER_WAIT_SECONDS` (60) for Docker to answer. Each runs the kit's `bin/deliver.sh` of its own release (the
template at `v1` names that release), and reads the branch and the push from GitLab's own variables.

## Commands
Clone the kit at `v1` (or the release your pipeline names) to run them on your own machine:
```sh
git clone --depth 1 --branch v1 https://github.com/entirely-workspace/hyperscaler-delivery.git /tmp/censhare-kit
```

| Command | What it does |
|---|---|
| `bash /tmp/censhare-kit/bin/validate.sh [folder]` | The checks the cell runs on your package, with no AWS and no network: python3 for a customization, Node for workflows, and for functions (`PACKAGE_TYPE=functions`) Node and Docker with each image built for linux/arm64. Exit 1 when the cell would refuse it. The pipelines run it before they store anything. |
| `bash /tmp/censhare-kit/bin/deliver.sh --customer … --packages-bucket … --stage dev --publisher-role …` | What the Action runs, for any other CI with OIDC sign-in to AWS. It signs in with the token in `AWS_WEB_IDENTITY_TOKEN_FILE`; without `--publisher-role` it uses the AWS credentials already set. `--help` lists every flag. |
| `bash /tmp/censhare-kit/bin/pull-back.sh --cell https://<cell>/solution-console/ [--capture] [--into <branch>] [--allow-conflict]` | Takes a cell's live changes (commands saved in the Admin Client, hotfolder rules) into a branch and a pull request. `--from capture-<cell>-<time>.zip` takes a capture you downloaded instead. It stops, and names the file, when the branch the pull request goes into has changed one of those files since the commit the cell runs (another stage's change, merged first); `--allow-conflict` goes on, and you resolve the conflict in the pull request. Paths marked environment-specific on the cell are not in a capture: it says how many were left out. |
| `bash /tmp/censhare-kit/bin/pull-back-workflows.sh --cell https://<cell>/solution-console/ [--into <branch>]` | The same for workflows and functions changed live, in your clone of the automations repository. |
| `bash /tmp/censhare-kit/bin/pull-back-switched.sh --cell https://<cell>/solution-console/ --stage <dev\|test> [--into <branch>]` | The workflows and Lambdas switched to an earlier version on that stage, each from the commit of its pinned version, as one pull request, in your clone of the automations repository. |

A few checks need the cell and run only there: the Censhare assets your variants replace, the customer's settings and
secrets, and the packages already active in the cell.
