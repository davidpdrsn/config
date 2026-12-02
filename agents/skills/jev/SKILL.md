---
name: jev
description: "Use when told to use Jev, or a decision or classifier model, and when a task needs many items labeled, scored or answered yes or no, such as sorting messages, triaging issues or judging screenshots."
---

Jev is TypeSafe's decision model. It isn't a CLI, a binary or a repo. Call it from a `codemode` script with `models.classify`. It answers typed questions about a JSON state you pass it and returns probabilities, not prose.

Use `typesafe/jev-latest`. It is the only Jev route with credentials. `models.getAvailableOfType("classifier")` shows what works. Calls cost nothing and are very fast.

## Calling it

```js
const jev = await models.getModelOfType("classifier", "typesafe", "jev-latest");
const result = await models.classify(jev, {
  state: { file: "src/main.rs", diff },
  questions: {
    lang: {
      type: "choice",
      instructions: "Which language is the file?",
      criteria: { rust: "Rust source", other: "Anything else" },
    },
    risk: {
      type: "score",
      instructions: "How risky is the change?",
      criteria: ["trivial", "small", "moderate", "large", "dangerous"],
    },
    tests: {
      type: "bool",
      instructions: "Does the diff add tests?",
      criteria: { true: "It adds or changes tests", false: "No tests" },
    },
  },
});
if (result.stopReason !== "stop") return result.errorMessage;
return result.answers;
```

`state` is any JSON object. One call answers every question about that state. For a list of items, call `classify` once per item with `Promise.all`. At most four calls run at once and the rest wait.

## Getting the items into the script

A codemode script has no file system, so it loads data through tool calls. `tools.bash({ command })` resolves to `{ output, truncated, exitCode }`, not a string. `tools.read({ path })` resolves to a string. Both cut output at 50 KB, so a script can't load a large JSON file in one call.

Fetch each item with its own call instead. List the item ids first, then load and classify each item in the same `Promise.all`:

```js
const list = await tools.bash({ command: "gh issue list --state open --limit 500 --json number --jq '.[].number'" });
const numbers = list.output.trim().split("\n");
const results = await Promise.all(numbers.map(async (n) => {
  const r = await tools.bash({ command: `gh issue view ${n} --json number,title,labels,body` });
  const issue = JSON.parse(r.output);
  issue.body = issue.body.slice(0, 3000);
  return { n, result: await models.classify(jev, { state: issue, questions }) };
}));
```

For files, such as source files, read each one with `tools.read` in the same way. Return a compact summary from the script, such as one line per item, instead of the raw results.

`classify` doesn't throw on provider errors. Check `stopReason` and read `errorMessage` when it is `"error"`.

## Answers

`result.answers` maps each question id to its answer:

- `choice` gives `{ choice, probabilities, confidence }`. `choice` is the label with the highest probability.
- `score` gives `{ score, confidence }`. `score` is the expected level index, from 0 to `criteria.length - 1`, and can be fractional. List the levels lowest first.
- `bool` gives `{ probability }`, the probability of `true`. Pick a threshold, such as 0.5.

Report the probability or confidence along with the answer when it is far from certain.

## Images

Pass image blocks in `images` next to `state`. `tools.read({ path })` on a PNG or JPEG returns a block that works there. Image input on TypeSafe's API is experimental.

## Writing good questions

- Name what each label or level means in `criteria`. Jev only sees those descriptions and `instructions`.
- Give choices that don't overlap, and add an `other` label when an item may fit none.
- Put only the data the question needs in `state`. The context window is 64K tokens.

The full API reference is in `~/code/pi/packages/coding-agent/docs/codemode.md`, section "Classify".
