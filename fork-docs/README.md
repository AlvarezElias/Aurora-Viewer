# Personal fork documentation

Research, epics and implementation plans specific to the personal fork.
Follow [FORK_WORKFLOW.md](../FORK_WORKFLOW.md) and
[AGENTS.md](../AGENTS.md) before working on an entry.

These documents belong on personal `develop` and branches derived from it.
Keep them out of the official `main` mirror, upstream feature PRs and the
official wiki. The separate `fork-docs/` tree intentionally avoids adding
personal research to the upstream `docs/` wiki catalogue.

## Epics

| Epic | Research status | Implementation status | Next task |
| --- | --- | --- | --- |
| [Apple Silicon graphics](epics/apple-silicon-graphics/README.md) | GFX-003 SSIL source/filter/reference and native creation/allocation evidence recorded | GFX-001 experimental on its separate local branch; GFX-003 source prototype and native support probe tested, with no neural frames encoded | [GFX-003: guides and encoded native comparison](epics/apple-silicon-graphics/tasks/GFX-003/README.md) |

## Keeping the records useful

- [WISHLIST.md](../WISHLIST.md) records desired features and links to research.
- An epic records the common analysis, dependencies, decisions and task index.
- Each task has its own folder, stable ID, acceptance criteria and evidence
  status. Keep future implementation notes and measurement records there.
- [TASKS.md](../TASKS.md) records active implementation, personal integration
  and outstanding validation; update only the current task's entries.
- Source review, hardware support, a working prototype, a measurement and
  human acceptance are separate facts. A documentation merge proves none
  of the runtime milestones.
- Mark the original source-review date separately from later document edits.
  Recheck API versions, project licences and upstream activity before coding.

## Collaboration and presentation tools

- [Working together](COLLABORATION.md): scope, communication and the three
  project skills plus the reviewer definition.
- [Tracker](TRACKER.md): task metadata, evidence gates and offline HTML generation.

Use English in this repository and its generated presentation. The earlier
personal Spanish files remain a historical record; current presentation data
comes only from this Markdown tree. No MCP is installed or configured.
Do not commit proprietary model weights, runtime DLLs, cache contents,
personal paths, grid data or credentials as research evidence.
