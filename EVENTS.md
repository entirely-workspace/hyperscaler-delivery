# Events: what a workflow can react to

A cell publishes what happens to its assets as events on its own event bus. A workflow you deliver
([automations/](automations/README.md)) starts when an event matches its `trigger`. This page is the contract: you may
rely on what it says, and a change to it comes with a new edition.

The schemas are in this kit, in [`docs/events/`](docs/events/), one JSON Schema file per detail type.
`bin/validate.sh` checks every workflow trigger against them before anything is delivered, so a trigger on an event
that does not exist fails on your machine, not in the cell.

## The bus

Each cell has one bus. Three sources publish to it:

| Source | What | For you |
|---|---|---|
| `censhare.server` | **The catalogue** below: asset, relation, workflow and master-data events from the Censhare server | Yes. Trigger on these |
| `censhare.hyperscaler` | The cell's own indexing steps | No. Their shape follows the indexing work and may change |
| `censhare.functions` | What customer functions publish | Yours to define |

**Always match the source as well as the detail type.** `asset.created` exists under both `censhare.server` (every new
asset) and `censhare.hyperscaler` (a picture has been described). The bus keeps all three sources for 30 days, so a time
window can be replayed to a rule.

## The catalogue

Every catalogue event has `source: censhare.server`. Its `detail` is a JSON object. Members with no value are left out,
never sent as `null`.

| Detail type | When | Extra members |
|---|---|---|
| `asset.created` | A new asset | |
| `asset.changed` | A user, the REST API or a function checked in a new version | |
| `asset.deleted` | An asset was deleted | `type` only: the asset is gone |
| `workflow.step-changed` | An asset moved to another workflow step | `workflowId`, `workflowStep`, `previousWorkflowId`, `previousWorkflowStep` |
| `workflow.state-changed` | A workflow state changed | `workflowState`, `previousWorkflowState` |
| `workflow.assignee-changed` | The assignee changed | `assignee`, `previousAssignee` (party ids) |
| `relation.created` | A relation was added. The asset is the parent | `childAssetId`, `childAssetVersion`, `relationType` (for example `user.marker.`) |
| `relation.deleted` | A relation was removed. The asset is the parent | the same |
| `custom.<name>` | Your own event, raised from a workflow step (below) | `event`: `<name>` |
| `masterdata.changed` | A master-data table changed: roles, domains, people, asset types, workflows | `schema`, `table`; when known `added`, `modified`, `removed`, and up to 100 `ids` |

A previous value that did not exist is left out.

### Members every event has

| Member | Meaning |
|---|---|
| `version` | The detail's schema version, `1`. Raised only for a change a subscriber could break on. A new member is not one |
| `assetId`, `assetVersion` | The asset, and the version the event is about |
| `userId` | The party id of the user who made the change, when it is known. Absent on relation events, on `asset.deleted`, and on a workflow change made in place |
| `serviceIdentity` | When the change was made by an automation's own Censhare person: its app client id. Use it to skip what your workflow, or another, wrote itself |
| `correlationId` | A trace id, new for each event. A run the event starts joins that trace |

Present when the asset could be read at publish time: `name`, `type` (for example `picture.`, `text.`, `product.item.`),
`domain`, `domain2`, `workflowId`, `workflowStep`. They are read **when the event is published**, not when it was raised,
so a burst of changes reports the asset as it is by then.

`masterdata.changed` is about a table, not an asset. It carries counts and, for tables keyed by a number, ids. The
records themselves are never published, because the party table is people's data.

### An event, and a trigger for it

```json
{
  "source": "censhare.server",
  "detail-type": "workflow.step-changed",
  "detail": {
    "version": 1, "assetId": 18342, "assetVersion": 4, "name": "Spring catalogue cover", "type": "picture.",
    "domain": "root.solution-admin.organization.media.", "domain2": "root.",
    "workflowId": 10, "workflowStep": 30, "previousWorkflowId": 10, "previousWorkflowStep": 20
  }
}
```

In `workflows/workflows.json` a flow names the source and the detail type, and may narrow it with a `filter` on the
event's `detail`:

```json
{ "name": "cover-approved", "definition": "cover-approved.asl.json", "timeoutMinutes": 5,
  "trigger": { "source": "censhare.server", "event": "workflow.step-changed",
               "filter": { "type": [{ "prefix": "picture." }],
                           "domain": [{ "prefix": "root.solution-admin.organization.media." }],
                           "workflowId": [10], "workflowStep": [30] } } }
```

A filter maps a `detail` member to the values it may have, any one of them. A value matches exactly, or as
`{ "prefix": "..." }` everything that starts with it (a sub-domain, a subtype). Name only members the schema lists;
`bin/validate.sh` refuses anything else. A flow without a filter starts for every event of that type.

## What is published, and what is not

**Published:** the current version of an asset in the customer's library.

**Not published:**

- A checked-out working copy.
- Censhare's own assets: those in `root.`, `root.common-resources.` and `root.global-share.`, templates, `module.*`
  assets and `temp.*` assets. This is the same rule the Media page and the search index use.
- The child's side of a relation. A relation is published once, from the parent's side. Relation updates (placements and
  sorting write them often) are not published.
- Updates that are not a check-in, unless a person or an integration changed values in place. The preview maker and
  the search index write these several times per upload, and an automation should react to what a person or an
  integration did. That is a check-in, or a change of values in place: the web client's inline edit, and since #2238
  a Cloud API asset update (`/api/assets/update`, `update-sync`) that adds no new file. Those come as `asset.changed`
  for the version that was edited, at most once a minute per asset, up to about a minute after the save (#2236).
- Censhare's internal custom events.

**Custom events.** Raise your own from a workflow step: set the step's async event to `bus.<name>`, with `<name>` of
lower case letters, digits, `.` and `-` (at most 63 characters). Every asset that enters the step then publishes
`custom.<name>`. The kit's example flow is started by `custom.example`, which nothing sends.

## Delivery

- **At least once.** The server retries what the bus refuses, and queues what still cannot be delivered, so a failure
  on the way delays an event and does not lose it. A retried event can arrive **twice**, and after newer events of the
  same asset. Ask for a flow to run once per asset or once per change with `dedupe`:

  ```json
  "dedupe": { "by": ["detail.assetId", "detail.assetVersion"], "days": 7 }
  ```

  The deploy adds a step in front of the flow that records the key and ends the run at once ("already handled") when it
  has seen it. Leave `days` out to remember a key for good. `"id"` keys on the delivery itself.
- **No ordering** between events, even for one asset. Use `assetVersion` and the event's `time`.
- **A flow does not start on its own writes.** What a workflow changes through its login publishes events too, with
  that login in `detail.serviceIdentity`. By default no flow starts on an event a workflow of the cell caused. Set
  `"includeOwnWrites": true` in the trigger only if you mean it, and then make sure the flow's filter cannot match
  its own changes, or it starts itself again.
- **Some events never say who made the change:** `asset.deleted`, `relation.created`, `relation.deleted` and
  `masterdata.changed`. The own-writes rule cannot tell a workflow's change from anyone's on them, so a workflow that
  logs in to Censhare and triggers on one of these must set `includeOwnWrites` and make sure it does not cause that
  event itself. `bin/validate.sh` tells you.

## Switching events on

The publisher ships **off**: until something needs it, nothing reaches the bus. A customer's administrator switches it on
for a cell in the Admin Client, under *Event Forwarder (Amazon EventBridge)*, with Save and Activate. There are two
switches, one for asset events and one for `masterdata.changed`. To have it on for every cell of a customer, the
customer's package owns the two files `app/modules/event_forward_eventbridge/publish.xml` and `publish-masterdata.xml`
with `enabled="true"`, as an `owns` entry each. A package may own just one of them. Ask the customer's administrator,
who can also capture the switch back into git ([GUIDE.md](GUIDE.md#taking-live-changes-back-to-git)).

The Solution Console's Workflows tab, **Events** view, shows the catalogue with an example and a rule pattern for each
type, whether the publisher is on for the cell, the cell's custom events with the step that raises each, and which
rules listen to each type.

## Not in the catalogue

| What | Instead |
|---|---|
| A separate `asset.checked-in` | `asset.changed` is the check-in, or a change of values in place (Cloud API updates since #2238) |
| Which properties changed | A check-in carries no difference. Read the asset in a function |
| The domain of a deleted asset | The asset is gone when the event is published. Keep your own index from `asset.created` |
| Who made a relation change | Not known. Dedupe, or do not trigger on relations that your workflow writes |
