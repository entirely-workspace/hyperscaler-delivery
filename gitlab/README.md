# GitLab

Three things, from the Censhare partner kit v2026.12.28-32fb763d:

| | What it is | What you do with it |
|---|---|---|
| [example/](example/README.md) | A complete project for a customization: your package and its `.gitlab-ci.yml` | Copy it into your own project on gitlab.com, and follow its README |
| [workflows/](workflows/README.md) | A complete project for workflows and functions: `workflows/`, `functions/` and its `.gitlab-ci.yml` | Copy it into another project of yours on gitlab.com, and follow its README |
| `deliver.gitlab-ci.yml` | The kit's template, which both projects' `.gitlab-ci.yml` include by URL at `v1`, the release Censhare moves it to | Nothing: don't copy it. Your pipeline fetches it |

The template has three jobs for yours to extend:

| Job | For |
|---|---|
| `.censhare-deliver` | a customization, or workflows alone: no Docker |
| `.censhare-deliver-functions` | an automations project with `functions/` (and its workflows): Docker, and the kit builds each image from `functions/<image>/` as one linux/arm64 image |
| `.censhare-deliver-dev-cells` | the extra dev cells: a customization, or workflows alone |

`workflows/`'s `.gitlab-ci.yml` extends `.censhare-deliver-functions`. It needs a runner that can run GitLab's
`docker:dind` service: gitlab.com's own can.

Both projects can also deliver the customer's branding, from a `custom/` folder: see
[REFERENCE.md](../REFERENCE.md#custom-branding).

Every field, variable and command is in [REFERENCE.md](../REFERENCE.md).
