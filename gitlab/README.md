# GitLab

Two things, from the Censhare partner kit v2026.12.02-54a92849:

| | What it is | What you do with it |
|---|---|---|
| [example/](example/README.md) | A complete project: your package and its `.gitlab-ci.yml` | Copy it into your own project on gitlab.com, and follow its README |
| `deliver.gitlab-ci.yml` | The kit's template, which the example's `.gitlab-ci.yml` includes by URL at this kit's version | Nothing: don't copy it. Your pipeline fetches it |

The template has three jobs for yours to extend:

| Job | For |
|---|---|
| `.censhare-deliver` | a customization, or workflows alone: no Docker |
| `.censhare-deliver-functions` | an automations project with `functions/` (and its workflows): Docker, and the kit builds each image from `functions/<image>/` as one linux/arm64 image |
| `.censhare-deliver-dev-cells` | the extra dev cells: a customization, or workflows alone |

An automations project's `.gitlab-ci.yml` is the example's with `.censhare-deliver-functions` in place of
`.censhare-deliver` (the kit's `automations/README.md` shows it). It needs a runner that can run GitLab's `docker:dind`
service: gitlab.com's own can.

Every field, variable and command is in [REFERENCE.md](../REFERENCE.md).
