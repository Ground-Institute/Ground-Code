---
name: ground-commands
description: Every ground subcommand with a working example. Written by press from the modules that implement them.
---

```sh
# search past hook events by wildcard pattern
# (see: ground events)
ground shovel PostToolUse "*pr create*"
# or dump a session's transcript:
ground shovel session ses90l3m

# post the pbt's attestations to their backends (make install does):
ground attest

# the sessions that branched from the one this ground runs in, by their id:
ground forks
# the same, as the data ag draws:
ground forks json
# this session's key and name go to one of them, and its key comes here:
ground forks give fa8a1589-576c-4ecb-84c8-f7d0f357b448

# the session this ground runs in takes a name at its node, by its own key;
# a name another agent holds is refused, and so is what the node holds to be no name:
ground name Alder

# the Authorization line for one request to a node, signed by ~/.qntx/key,
# for curl -H "$(ground sign <url>)" <url>:
ground sign https://api.q.sbvh.nl/n/l/api/plugins

# who this ground's pbt says administers the laye it names, and whether that laye says so too:
ground laye
# what this ground's pbt says of its laye, as the data that laye reads:
ground laye json

# the name each node this ground names says of itself, on the card its key signed:
ground node

# say something to the session that holds a name, as this session, by its own key:
ground say Slate "the build on k is red"

# say it with an A2UI v1.0 surface beside the words: the file holds one A2UI
# message, or a list of them, each with "version": "1.0":
ground say Slate --a2ui which-first.json "Which do I do first?"

# whether what was said was received, by the Task the saying answered with:
ground heard Slate 01a1d0c3-0922-759f-a495-a1e92e3a6851

# take back what this session said to a name, as long as it waits to be released:
ground retract Slate 01a1d0c3-0922-759f-a495-a1e92e3a6851

# say by hand that this session received what a Task said to its name; sky
# says so itself as it hands the words over:
ground received 01a1d0c3-0922-759f-a495-a1e92e3a6851

# bring this session's memory in step with its Memory Store at its node, both ways:
ground memory

# an Error a person was shown, told to Sentry whole: what was drawn, then the
# Error as sacred-error writes it, as the last line. ag hands it so; prints
# "left for Sentry" once it is left, and why not otherwise:
ground errored ag "a press errored: /api/collected/release answered 502
{\"id\":\"ag-2026-11-28T10:42:32Z-1\",\"severity\":\"error\",\"context\":{\"surface\":\"ag\"},\"title\":\"a press was not done\",\"at\":\"2026-11-28T10:42:32Z\",\"source\":\"ag\"}"

# what waits for this session, and what it said that waits for another, as mycelia kept them:
ground collected
# the same, as the data ag draws above the prompt:
ground collected json
# what a person does with what waits for an agent, made by mycelia in the person's session:
ground collected release Mycelia
ground collected hold Mycelia 18:00
ground collected cancel Mycelia 6f1c2a9d3b4e5f60

# where a rule in Claude Code's settings JSON says other than ground says:
ground disagreements

# take those rules out of the JSON, so only ground's stand:
ground agree

# timing table:
ground profile
# one event, its phases and its worst runs:
ground profile PreToolUse

# perform a ritual, by its name when that names one:
ground ritual grove
# or by project and ritual when it does not:
ground ritual q.sbvh.nl boxsurvival

# end a live performance, by its ritual or by the handle on the status line:
ground abort grove

# run by the script that starts a ritual's agent, what `claude --bg` printed on stdin:
ground bind ground-coinflip-1786812152 < started.txt

# every hook event ground answers to:
ground events

# set a .pbt in the one layout, or the pbt fixtures in a .d:
ground fmt controls/controls.pbt
ground fmt source/proto_test.d

# how much of each rate limit is used, and how the week got there:
ground usage

# what each build of ground cost to compile, as the node holds it:
ground ctfe
# the same rows as the book draws them:
ground ctfe tex

# list tools from a stdio MCP server, in-process through libmcp:
ground mcp tools/list '{}' -- /path/to/server arg
# call a tool (no shell is used to start the server):
ground mcp tools/call '{"name":"echo","arguments":{"text":"hello"}}' -- /path/to/server

# a text with fixtures in place of what names a person, what was found on stderr:
ground scrub < text

# every transcript's lines kept, and each file checked against what was kept:
ground keep
# what is kept sent to a node reached directly, the primary signing and carrying none of it:
ground keep send http://k.tail.sbvh.nl:8770

# how many days of transcripts the node has not been sent, and how many minutes the
# oldest row of the stream has waited, as the data ag draws:
ground behind

# hand out up to 64 waiting rows as the list a node takes, on one line, then read the node's answer:
ground handed
# up to 256:
ground handed 256

# strip the bulk out of the db (make install does):
ground decay

# what a hooks.json entry has agy run, the event's JSON on stdin:
ground_hook agy PreToolUse

# an ACP client runs it and speaks JSON-RPC on its stdin and stdout:
ground_code
# sign in to the qntx block's node: approve the link it prints with your passkey:
ground_code login

# run by Claude Code and codex on every hook event, the event's JSON on stdin:
ground_hook < event.json

# what ground covers of each pinned agent's hook contract, per event and version,
# and what ground code and libacp's client side cover of the pinned ACP schema, per method:
ground_parity
# one event's keys per version, covered and missing:
ground_parity PostToolUse
# one ACP method's, read and written by ground code, and by libacp's client side:
ground_parity session/prompt

# the driver a ritual forks, one per performance, by the performance id:
ground_drive ground-coinflip-1786812152

# the courier, with "timeout": 86400 on its hook entry
ground_sky $PWD
```
