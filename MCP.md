# MCP: connecting an AI agent to a cell

Every cell has an MCP server (Model Context Protocol), so an AI assistant such as Claude can search and read the
customer's library. This page is for a partner who builds or connects an agent for a customer. Today the tools only
**read**.

## What it guarantees

- **The agent acts as the person who signed in, never as an administrator.** Every call carries that person's sign-in
  token, and Censhare decides what they may see. There is no service account that can read the library, so an agent
  cannot be made to show someone an asset they could not open themselves.
- **An asset the person may not see is the same as one that does not exist.** `get_asset` answers `found: false` for
  both. Search results are checked against the person's permissions before the agent sees them.
- **Nothing is changed.** All tools on this page are read only. The automation tools hand back files and deploy
  nothing.
- **Questions are not logged.** A call logs which tool ran, never the arguments.

## The tools

| Tool | Use it to | Inputs |
|---|---|---|
| `search_semantic` | Find assets by the words recorded about them (name, type, state), matched by meaning | `query`, `limit` (1 to 25) |
| `search_visual` | Find pictures by what they **show**: a subject, scene, mood, colour | `query`, `limit` (1 to 25) |
| `search_metadata` | Find assets by recorded facts: asset type, name fragment, newest first | `type_prefix`, `name_contains`, `limit`, `sort_by` |
| `search_similar` | Find pictures that look like a given picture: copies, burst frames, the same series | `assetId`, `limit` (1 to 50) |
| `get_asset` | Read one asset: its attributes and, when indexed, a description and the text printed in it | `assetId`, `include` |
| `get_image` | Fetch the picture itself, as a thumbnail or a preview, so it can be looked at | `assetId`, `size` |
| `get_relations` | Read an asset's relations in both directions: duplicates, series, collections, placements | `assetId`, `types` |
| `get_text` | Read an article's title, strapline, subtitle and body as Markdown | `assetId` |
| `get_layout` | Read a layout's pages, boxes and the assets placed in them, as last stored from InDesign | `assetId` |
| `index_status` | Check which assets are in the search indexes. A lookup, not a search | `assetIds` |

Choose `search_visual` for what a picture shows, `search_semantic` for what is written about an asset, and
`search_metadata` when the question turns on a fact. Tool descriptions are what the agent reads to choose, and the
server publishes them to the client itself.

Notes for an agent's author:

- A search covers the **customer's library**, not Censhare's own configuration assets, the same as the Media page.
- Search by meaning depends on the index. A picture that has not been described yet is found by name, not by what it
  shows. `index_status` tells you which.
- `get_image` returns the picture as image content, plus a `viewUrl` in text. The link opens Censhare's own web client,
  which asks anyone who is not signed in to sign in. It is deliberately not a public image address. Whether a client
  shows the picture inline is up to the client, so quote the link when the reader should look at it.
- Images are capped at 3 MB. `thumbnail` is about 250 pixels, enough to recognise a picture. Ask for `preview` only to
  judge detail.
- Errors come back as results flagged as errors, not as protocol failures, so an agent can read the reason.

## Writing an automation with the agent

On a cell that takes automation deliveries, the agent can help a person write a function or a workflow for **that
cell**: they describe it in plain words, and the agent gets files that already pass the cell's checks. The agent hands the
files back. The person puts them in the automations repository (`automations/` of the kit) and pushes, and the
pipeline delivers them as usual. These tools never write to a repository, never run a function and never deploy:
nothing reaches the cell until the person delivers it.

With a tool or connector of your own that can write to your repository (for example Claude Code with `git` and `gh`, or
with `git` and your AWS credentials for CodeCommit), the agent can put the files on a branch and open a pull request
there, as you and with your rights. The cell's server never does: it doesn't know your repository (decision 0020). Your
pipeline checks the pull request and delivers after the merge; `get_delivery_status` with the merge commit shows the
cell's answer.

| Tool | Use it to | Inputs |
|---|---|---|
| `describe_cell_automation` | Read what the cell allows: trigger types, Censhare's events and the members a filter may name, a workflow's task types, the limits. Also the functions and workflows the cell runs, and the commit each was delivered from | none |
| `scaffold_function` | Start a function: its `functions/functions.json` entry and `functions/<name>/` with the kit's `Dockerfile`, a Python handler and its test. Checked before it comes back | `name`, `description`, `triggers`, `vendor`, `package`, the repository's current `functionsJson` |
| `scaffold_workflow` | Start a one-step workflow that calls a function: its `workflows/workflows.json` entry and `workflows/<name>.asl.json`. Checked before it comes back | `name`, `function`, `trigger`, `vendor`, `package`, the current `workflowsJson` and `functionsJson` |
| `validate_automation` | Run delivery's checks of the files, with this cell's rules: the same code as the cell's deployers, at the cell's release. Delivery also checks what is live then (a function a running workflow calls, the secrets a flow names), so a delivery can still be refused | `files`: path → content |
| `get_delivery_status` | See what the cell answered to a pushed commit: activated, refused with the reason, or still in progress, and whether the cell runs it now | `commit` |

- `validate_automation` checks `functions/functions.json`, `workflows/workflows.json` and the definitions it names. The
  images are built by the kit in your pipeline, and their contents aren't checked here.
- A workflow that starts on a Censhare event and calls a function triggered by the same event runs that function
  twice for each event. The check says so in its notes: keep the trigger on one of them.
- Send `functionsJson` and `workflowsJson` from your repository so the scaffold adds to them. Without them, it starts from
  the kit's files and checks a workflow against the functions the cell runs now.
- Any person signed in to the cell's MCP server can scaffold and validate. `describe_cell_automation` and
  `get_delivery_status` show what the cell has delivered and runs, so they are for members of the Solution Console's
  groups only, who see the same in its Workflows and Deployments tabs; others don't get them listed. On a customer
  cell, as in the Solution Console, that also takes single sign-on: a password account in those groups doesn't get
  them. None of the tools reads a package's files.

## Connecting a client

The server is a remote MCP server with OAuth sign-in. In Claude, add a **custom connector** with:

| Field | Value |
|---|---|
| URL | The cell's MCP address, ending in `/mcp` |
| OAuth client id | The cell's MCP client id. It has no secret: the client is public and signs in with PKCE |

Ask the customer's administrator for both values: they are outputs of the cell, and a partner has no console access to
it. Use the address as given. It is not the address people open in the browser, because the sign-in discovery documents
must be served from the same place as `/mcp`.

The person then signs in with their own Censhare login, the same one they use in the browser, and approves the
connector. If the cell uses a company sign-in, that is what they see.

Claude's two callback addresses are accepted unless the customer's environment names its own list. A client other than
Claude needs its callback added to that list: ask Censhare to add it, at the customer's request.

## Checking it works

1. Connect as a person who can see a known asset.
2. Ask the agent to run `search_metadata` with that asset's type and name. It should appear.
3. Ask for `get_asset` on an asset the same person may not see. It must answer `found: false`.
4. Ask a visual question (`search_visual`) and `get_image` on a result.

If the connector never connects, the usual causes are a wrong address (the browser address was used), a wrong client id,
or a callback that is not on the cell's list.

## What is not here yet

| Not offered | Why |
|---|---|
| Writing: changing metadata, saving a text, creating a task, relating assets | Planned on a separate surface with a preview step and a version check, so a concurrent edit is never overwritten silently. Not available |
| Editing a layout | It needs a layout rendered by InDesign Server or in the browser. Agents read layouts only |
| Uploading files | Use the Upload page, or an SFTP window arranged with the customer's administrator |

Do not build on what is planned. The list of tools above is the contract today; a new tool is announced in the release
notes of the edition that adds it.
