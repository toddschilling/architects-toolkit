# Fast Events, Slow Work: Bridging Pub/Sub to Long-Running Tasks

We've spent three articles on Grow Co.'s pub/sub adoption — why it fixes coupling direction, how to design topics and messages so they hold up at scale, and how to govern the schema once a second team depends on it. All three quietly assume something: that reacting to an event is fast. A subscriber wakes up, does a small unit of work, and is ready for the next message a few milliseconds later. Most of the time that's true. This article is about the times it isn't.

## When "handle the event" means "start a job"

Recall Certification from the coupling article: it subscribes to `CourseCompleted` because it needs to decide whether the learner just earned a badge. For a simple internal badge, that decision is fast — a lookup and a flag flip. But Grow Co.'s enterprise customers want more than a flag: a signed, verifiable credential, registered with an external credentialing network so a hiring manager can check it later. That call is slow — anywhere from ten seconds to a few minutes, sometimes longer during the network's own nightly maintenance windows — and it's rate-limited per account, so Certification can't just fire one off per learner as fast as messages arrive.

That's a different shape of problem than anything the earlier articles cover. Certification still legitimately subscribes to `CourseCompleted`. It just can't finish reacting to it inside the same beat it consumed the message.

## The instinct that gets you into trouble

The obvious move is to do the slow work right there in the Kafka consumer's handler — call the credentialing network, await the response, then commit the offset. It's the least new code, and for a while it works. The trouble shows up under load: a handler that blocks for two minutes is a handler that isn't polling Kafka for two minutes, which drags on consumer-group lag and can trip a rebalance if the broker decides the consumer's gone quiet. A rate-limit rejection from the credentialing network isn't really the same kind of failure as a bad deserialize, but it ends up going through the same retry-and-dead-letter path anyway, because that's the only failure path the consumer has. Certification's team ends up building bespoke backoff, rate-limiting, and job-tracking logic inside what was supposed to be a simple event handler — and every other team with a slow reaction downstream of an event reinvents a slightly different version of the same thing.

## A shared library doesn't fix it either

The next instinct, once that pain is visible, is to pull the common part — "translate an event into a durable, retryable unit of work" — into a shared library every affected consumer imports. It stops the duplication, but look at what it costs: that library now depends on both the event-streaming SDK and whatever the task queue is, and every consumer that imports it inherits both dependencies whether it needs them yet or not. A version bump in either transport ripples through every team that imported the bridge. This is the same lesson as "just make it async" from the coupling article, one layer up: packaging the fix as something everyone depends on doesn't remove the coupling, it just relocates it into a library nobody quite owns.

## What changes when the bridge does one thing

The version that actually holds up is smaller than it sounds: a standalone component whose only job is to subscribe to the event and enqueue a task. It imports the event-streaming SDK and the task-queue SDK directly, translates one to the other, and nothing else depends on it — it's a leaf, not a shared library. Certification's actual credentialing logic becomes a plain task-queue worker that has never heard of Kafka, `CourseCompleted`, or offsets; it just leases tasks and does slow work at whatever pace the credentialing network allows, scaling and failing independently of event consumption entirely.

The source for these bridges is worth centralizing even though the deployables aren't: put every event-to-task mapping, across every team, in one repo, and "what happens when `CourseCompleted` fires" becomes a question you can answer by looking in one place instead of by finding and reading six teams' consumer code. Nothing has to import that repo at runtime for it to be valuable — its job is to be read, by people and by tooling, not to be depended on.

## Where I'd stay honest about the limits

This isn't free, and I'd be skeptical of a version of this article that claimed otherwise:

- **It's another moving part.** A bridge that's down means the event was received and acknowledged, but the task never got enqueued — a new failure mode that didn't exist when the handler did the work inline, and one the owning team now has to monitor.
- **Delivery semantics change hands.** Kafka's at-least-once, offset-committed guarantee gets translated into whatever the task queue offers — a lease and a visibility timeout, typically — and that handoff is exactly where a message can go missing if the bridge dies between enqueueing the task and committing the offset. Getting that boundary right matters more than anything else in the bridge's code.
- **Granularity is a real decision, not a default.** One bridge per event type maximizes isolation but multiplies the number of small deployables to operate; grouping several mappings owned by the same team into one bridge cuts that number down at the cost of a shared blast radius if that bridge misbehaves. I'd group by owning team unless a specific mapping needs to scale or fail independently of its siblings.

## Where this leaves us

The question underneath all of this is the same one from the coupling article, just asked one hop further downstream: not "is this event handled synchronously or asynchronously," but "who has to know about whom, and for how long." A subscriber that does slow work has a legitimate reason to know about that work. It has no similar reason to know about Kafka, and the business logic that eventually does the slow work has even less reason to. Keeping those two concerns in separate, independently deployed pieces — with the mapping between them written down somewhere anyone can read — is, I think, what lets "the reaction to this event happens to be slow" stay a small fact about one mapping, instead of becoming an architectural property of the whole system.
