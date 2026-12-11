# 「[Opus 5.5, Sonnet 5.5, Fable 5.2] Background reminders at the next user prompt」

「[Opus 5.5, Sonnet 5.5, Fable 5.2] A Stop control can select `handler_params { delivery: "next_user_prompt" }`.」
「[Opus 5.5, Sonnet 5.5, Fable 5.2] Its message is queued for that session without blocking Stop or waking the agent.」
「[Opus 5.5, Sonnet 5.5, Fable 5.2] The next nonempty UserPromptSubmit includes the message in additionalContext and」
「[Opus 5.5, Sonnet 5.5, Fable 5.2] records the existing delivery receipt. The user's prompt is not rewritten.」

「[Opus 5.5, Sonnet 5.5, Fable 5.2] The queue remains Ground's attestation queue. Background watchers and their」
「[Opus 5.5, Sonnet 5.5, Fable 5.2] backlog counter exclude messages addressed to this route. A reminder is queued」
「[Opus 5.5, Sonnet 5.5, Fable 5.2] once per control per session; compaction does not replay an already delivered」
「[Opus 5.5, Sonnet 5.5, Fable 5.2] background reminder. Existing controls retain their immediate Stop behavior.」
