# Security policy

## Supported versions

NetScope is a local-network tool with no server component. Security fixes are shipped for the
latest release only.

| Version | Supported |
|---|---|
| 1.x | Yes |

## Reporting a vulnerability

Please **do not** open a public issue for a security problem.

Report it privately via GitHub's [Security advisory form](https://github.com/zopyx/mac-lanscan/security/advisories/new)
or by email to **info@zopyx.com**. Include:

- the affected version or commit,
- a description of the issue and its impact,
- reproduction steps or a proof of concept,
- your macOS version and Mac model.

You can expect an acknowledgement within three working days and a decision on the report within
ten. Please give a reasonable window for a fix before disclosing publicly.

## Scope

In scope:

- memory-safety problems in the packet, ARP/NDP or port-scanning code,
- crashes or denial of service triggered by malformed network responses or malformed data in the
  local persistence file,
- path traversal or file overwrite through the export or state-file code,
- any network egress that is not documented in the privacy section of the README.

Out of scope:

- the fact that a LAN scanner can observe devices on your own network,
- results that are wrong because a device hides itself (see the limitations in the README),
- issues that require root or a compromised local account,
- social-engineering scenarios.

## Design constraints that matter for security

- NetScope runs unprivileged and installs no helper tool, launch agent or system extension.
- It opens no listening socket and accepts no inbound connections.
- It writes exactly two things: the state file under
  `~/Library/Application Support/NetScope/state.json` and files the user explicitly exports.
- The only outbound internet requests are the optional public-IP footer lookups
  (`ipapi.co`, `api64.ipify.org`). No identifiers of local devices leave the machine.
