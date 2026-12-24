# MCP::ArcRaiders

MCP and REST server that gives AI assistants access to ARC Raiders game data.

## Synopsis

```perl
use MCP::ArcRaiders;

# stdio MCP server (Claude Desktop and other MCP clients)
MCP::ArcRaiders->new->run_stdio;

# or mounted in a Mojolicious app
use Mojolicious::Lite;
my $mcp = MCP::ArcRaiders->new;
any '/mcp' => $mcp->server->to_action;
app->start;
```

## Description

MCP::ArcRaiders wraps [WWW::MetaForge::ArcRaiders](https://metacpan.org/pod/WWW::MetaForge::ArcRaiders)
in [MCP::Server](https://metacpan.org/pod/MCP::Server) tools. It holds no game
data of its own: items, ARCs, quests, traders, Ermal, the hideout, weekly trials,
event timers and map markers all come from the MetaForge API. A tool answers
with JSON; some answer an empty result with a plain sentence, others with an
empty list.

## Data source

All game data comes from [MetaForge](https://metaforge.app/arc-raiders)
(<https://metaforge.app/arc-raiders>). The MetaForge terms ask public projects to
name the source with a link to that address. The server does so in its MCP
instructions, in the `info` of its OpenAPI description and on its `/` page; name
MetaForge wherever you show its data. MCP 0.15 sends the instructions in its
answer to `server/discover`, not in the `initialize` handshake of older protocol
revisions.

Answers are cached on disk and fetched again after a while:

| Data | Fetched again after |
|---|---|
| items, ARCs, quests, hideout, map markers | 6 hours |
| traders and Ermal | 1 hour |
| weekly trials | 15 minutes, at the latest when the trial window ends |
| event timers | the start of each hour |

The distribution ships two executables:

- `mcp-arcraiders` - MCP server over stdio
- `mcp-arcraiders-http` - Mojolicious server with the MCP endpoint at `/mcp`,
  a REST API under `/api/...` and an OpenAPI description at `/openapi.json`

## Tools

| Tool | REST route | Purpose |
|---|---|---|
| `search_items` | `GET /api/items` | search items by `search` or `id`, limited by `limit`; `includeComponents` for the full form |
| `get_item_details` | `GET /api/items/:name` | full details of an item by name: components, recycling both ways, sellers, usage, ARC drops, mods, locations |
| `get_arcs` | `GET /api/arcs` | ARC enemies; `include_loot` (default on) |
| `get_quests` | `GET /api/quests` | overview of all quests (every page); `trader`, `name` |
| `get_quest_details` | `GET /api/quests/:quest` | one quest in full, with rewards and manifest |
| `get_traders` | `GET /api/traders` | traders and their inventories |
| `find_item_seller` | `GET /api/items/:name/sellers` | which trader or Ermal offer sells an item |
| `get_ermal` | `GET /api/ermal` | Ermal's offers and permanent services |
| `get_hideout` | `GET /api/hideout` | hideout stations, what each level needs; `station`, `level` |
| `get_weekly_trials` | `GET /api/weekly-trials` | running and coming weekly trials with their window |
| `get_event_timers` | `GET /api/events` | scheduled events; `region` |
| `get_active_events` | `GET /api/events/active` | events running now; `region` |
| `get_map_data` | `GET /api/maps/:map` | map markers by `category`, `subcategory`, `search` |
| `list_maps` | `GET /api/maps` | available maps with display names |
| `calculate_requirements` | `POST /api/requirements` | crafting materials for a list of items |

## Usage

### Claude Desktop (stdio)

```json
{
  "mcpServers": {
    "arcraiders": { "command": "mcp-arcraiders" }
  }
}
```

### HTTP server

```bash
mcp-arcraiders-http daemon -m production -l http://*:3939
```

Claude Desktop connects to the MCP endpoint:

```json
{
  "mcpServers": {
    "arcraiders": { "url": "https://your-server/mcp" }
  }
}
```

The REST API answers errors as JSON: 400 for bad input, 404 for what is not
there (unknown paths under `/api` too), 502 when the request to MetaForge fails. A slash in an item or quest name
is sent as `%2F`; a proxy in front of the server has to let that through. Boolean
query parameters are off with `0`, `false`, `no` or `off`.

### ChatGPT Actions

Import `https://your-server/openapi.json` as an Action schema. The environment
variable `OPENAPI_SERVER_URL` overrides the server URL in the generated
specification.

### Custom API object (tests)

```perl
my $mcp = MCP::ArcRaiders->new(
    api => WWW::MetaForge::ArcRaiders->new(ua => $mock_ua),
);
```

## Installation

```bash
cpanm MCP::ArcRaiders
```

## Testing

```bash
prove -lr t/                           # mocked API fixtures, no network
USE_LIVE_API=1 prove -lv t/live.t      # every tool once against the real MetaForge API
```

The fixtures in `t/fixtures` are copies of live MetaForge responses (the two map
files hold a verbatim excerpt of the markers).

## License

This software is copyright (c) 2026 by Torsten Raudssus.

This is free software; you can redistribute it and/or modify it under the same
terms as the Perl 5 programming language system itself.
