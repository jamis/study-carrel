See @DECISIONS.md and @PLAN.md.

DECISIONS.md is an index: before changing a feature, read its topic file in `docs/decisions/`. When a decision changes, update the topic file and its line in the index together.

## implementation

- Before implementing any requested feature or change, propose an implementation plan. The plan should prioritize writing tests (TDD-style) before writing code. Then, WAIT for the developer to approve it before proceeding.
- For any structural change that impacts the user interface, always prototype first and wait for developer to approve it, before proceeding. Static prototypes are fine, unless an interactive prototype is requested. Text-only changes (those that change only wording in the UI) are not considered structural.
- Prototypes are transient files and are never staged or committed.
- After implementation, spawn a `reviewer` subagent with no context from the current session, and instruct it to review your work. Report the results of the review.
