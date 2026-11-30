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
- **Nothing is changed.** All tools are read only. Writing is not offered, and nothing in this page promises it.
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
