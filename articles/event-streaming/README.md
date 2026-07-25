# Event Streaming Articles

These five articles follow the same fictional company, Grow Co., and build on each other in order. Each one assumes you've read the ones before it, so read them in this sequence:

1. **[The Messaging Toolbox: How SaaS Platforms Evolve From REST to Realtime](messaging-architectures-evolution.md)**
   Walks through Grow Co.'s growth from a plain REST API to a system that also needs queues, pub/sub, and realtime streaming (SSE/WebSockets) — each pattern introduced only when a genuinely new kind of problem shows up. Establishes the core framing used by the other two: four patterns, four different questions, none of them replacing the others.

2. **[Coupled in the Wrong Direction: What Pub/Sub Actually Fixes](coupled-in-the-wrong-direction.md)**
   Zooms into pub/sub specifically, using a `CourseCompleted` event with six downstream consumers to show that the real problem with direct calls (or queues used the same way) isn't synchrony — it's that the coupling points the wrong way. Pub/sub fixes this by letting producers announce facts instead of tracking who needs to know, while being honest about what it doesn't solve for free (contract ownership, debugging, consistency).

3. **[Designing Topics and Messages That Scale With the Org](designing-topics-and-messages.md)**
   Assumes you've already decided to use pub/sub and asks the longer-lived question: how do you design topics and message shapes so they still make sense after the org has fifty topics instead of five? Covers what belongs in a message, the claim-check pattern for large payloads, a five-segment topic naming convention (`{visibility}.{group}.{service}.{resource}.{version}`), versioning strategy, and public/private topics.

4. **[Schemas as Code: Managing the Contract Before It's Broken](schemas-as-code.md)**
   Turns to the process around the schema itself — how it's proposed, reviewed, and evolved once a second team depends on it. Covers keeping schemas version-controlled and compatibility-checked in CI, and argues for splitting the generic, CloudEvents-style envelope (event ID, type, timestamp, correlation ID) from a fully specific, registry-governed payload, rather than trying to build one generic schema that does both jobs.

5. **[Fast Events, Slow Work: Bridging Pub/Sub to Long-Running Tasks](bridging-events-to-long-running-work.md)**
   Addresses what the earlier articles quietly assume away: that reacting to an event is fast. Walks through why handling slow work inline in a Kafka consumer causes lag and rebalances, why a shared library between the event and task-queue SDKs just relocates the coupling, and argues for small, standalone bridge components — one per event-to-task mapping, source centralized for visibility, deployed independently so nothing has to import them at runtime.
