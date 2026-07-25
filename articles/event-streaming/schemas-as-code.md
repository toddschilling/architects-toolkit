# Schemas as Code: Managing the Contract Before It's Broken

We've spent this series moving from *why* pub/sub fixes the coupling problem, to *how* to design a topic and a message, and most recently to what actually goes inside that message and how it's validated. This piece is about something quieter than any of those: the process around the schema itself — how it gets proposed, reviewed, changed, and rolled out — because a schema that isn't managed carefully has a way of becoming exactly the kind of hidden coupling this whole series has been trying to design away from.

## A schema is a contract the moment a second team depends on it

It's worth sitting with why this matters as much as it does. Once `CourseCompleted` has six subscribers, the shape of that event isn't really Enrollment's private business anymore, even though Enrollment's code is the only thing that writes it. A field that Enrollment removes because it stopped needing it might be the one field Skills Graph was actually reading. This is the same insight from the topic-naming article, just applied one layer down: the schema is the contract, and contracts don't get to change unilaterally just because the team that publishes them didn't think anyone still needed a field.

The response to that isn't heavier process for its own sake — it's treating a schema change with roughly the same rigor as a change to a shared library's public interface, no more and no less.

## Schemas as code, reviewed like code

I think the instinct to keep schemas in a version-controlled repository, reviewed before they reach the registry, is close to non-negotiable at this point. A schema sitting only inside a registry's own UI is a schema with no history, no diff, and no review — which is a strange thing to accept for something every consumer depends on.

The part worth being deliberate about is what the review actually checks. A human reviewer can catch whether a field name makes sense, or whether a new required field really belongs on this event — but a human reviewer is a poor tool for catching whether a change is *technically* backward-compatible. That's a mechanical check, and it should run automatically before a schema change ever merges: most registries can tell you, without actually registering anything, whether a candidate schema would pass or fail the compatibility rules a subject is configured with. Running that as a required check on the pull request itself — not after merge, not as part of the publish step — means an accidental breaking change fails loudly in front of the person who wrote it, while it's still cheap to fix.

I'd default new subjects to the strictest compatibility mode that's reasonable for how the topic is actually consumed, and only loosen it where there's a specific reason to. It's a much smaller cost to occasionally have to add a default value to a new field than to occasionally break a consumer who couldn't see it coming.

One detail worth catching early, specifically because of how this series designed topics: since an event's action lives in the message rather than the topic name, a single topic legitimately carries more than one distinct schema — `CourseCompleted`, `CourseUpdated`, and `CourseDeleted` might all live on `public.learning.enrollment.courses.v1`. Most registries default to assuming one schema per topic, so this needs deliberate configuration to let each action's schema register and evolve independently under the same topic, rather than colliding the moment a second event type shows up.

## The question underneath the question

The harder design question isn't really process, though — it's what the schema itself should look like, and specifically whether there's such a thing as a generic, application-unopinionated schema worth building once and reusing everywhere.

I don't think a single generic schema for the actual business data holds up. It's tempting to imagine one shape flexible enough to describe any resource — a resource type, an ID, and a bag of loosely-typed attributes — but that flexibility comes at the cost of the one thing a schema registry exists to provide. A field typed as a generic map can't be meaningfully compatibility-checked, can't generate a typed class a consumer can safely work against, and quietly pushes all the real validation back into runtime code, which is precisely the fragility a schema registry was adopted to remove. So I don't think the actual payload — the part with `learnerId`, `courseId`, `completedAt` — should ever try to be generic. Making it fully specific to the resource and action isn't a workaround; it's the entire value of choosing a typed serialization format in the first place.

But I don't think that settles the matter, because a schema question and an envelope question look identical from a distance and aren't the same thing. Every event, regardless of resource, needs a small set of the same facts: an identifier, what kind of thing happened, when, who produced it, something to correlate it with related events. That part genuinely is generic, in the sense that it shouldn't be reinvented per resource — and there's already a reasonably mature standard for it rather than something worth designing from scratch. CloudEvents, a CNCF specification, defines exactly this: a small, required set of fields — an ID, a source, a type, a timestamp — that every event carries regardless of what it's actually about.

## Splitting the envelope from the payload

Where I've landed is that the useful line isn't "generic schema vs. specific schema" — it's "envelope vs. payload," and each side gets a different treatment.

CloudEvents' own Kafka binding points at a clean way to do this: rather than folding the envelope's fields into the same schema as the business data, its "binary" content mode places the envelope attributes into the Kafka message's headers, and leaves the message value as the payload alone, in whatever format it's serialized in. That maps naturally onto everything else in this series:

- **Headers carry the generic envelope** — event ID, action, timestamp, producing service, correlation ID, schema version. Every consumer, in every language, can read these off the headers without deserializing anything, and this part doesn't need registry enforcement in the same way the payload does, since it's a small, stable, shared contract rather than a business schema evolving on its own timeline.
- **The message value stays a pure, specific, registry-governed payload.** `CourseCompletedPayload` is exactly as specific as it needs to be, versioned and compatibility-checked on its own, with real typed fields rather than a generic shape trying to cover every possible resource.
- **The header's action field is what tells a consumer which specific payload schema applies** — the same role a router in a consuming service would use to dispatch to the right typed handler, which lines up with the multi-topic-subscription design from the SDK conversation.

If a team would rather keep the envelope inside the same serialized blob instead of in headers — some prefer this for simpler replay or archival tooling, where a single self-contained message is easier to reason about — schema references solve the duplication problem without requiring a generic payload: define the envelope once as its own schema, and have every payload schema reference it, rather than repeating the same five fields in every file. Either approach avoids the trap of the payload trying to be generic.

## Where I'd stay honest about the limits

None of this is free, and I don't want to leave the impression that it is.

- **The compatibility check in CI only catches what the compatibility mode is configured to catch.** It won't tell you that a field's *meaning* changed even though its type didn't — a `status` field that used to mean one thing and now means something adjacent will sail through a technical compatibility check while still breaking a consumer's assumptions. That's a review problem, not a tooling problem, and no amount of automation replaces a human who understands what the event actually represents.
- **Splitting envelope into headers has a real cost of its own:** headers aren't schema-registry-governed the way the payload is, so the envelope's own shape is enforced by convention and shared library code, not by the same mechanical guarantee. That's a reasonable trade for the flexibility it buys, but it's worth being honest that "generic" here means "consistently applied," not "as rigorously enforced as the payload."
- **Schema references add a small amount of indirection** a new engineer has to learn to trace — resolving what `envelope.avsc` actually contains means following a reference rather than reading one file top to bottom. Worth it, in my view, but not nothing.

## Where this leaves us

I think the pattern that holds up is the same one this series keeps landing on: keep the thing that's genuinely shared — the envelope, a handful of facts true of every event — genuinely shared, and let the thing that's genuinely specific to a business event stay specific, typed, and reviewed like the contract it actually is. A schema registry earns its keep on the specific half of that split; a small, stable, standards-informed envelope earns its keep on the generic half. Trying to make one schema do both jobs is, I think, where most of the awkwardness in a system's event schemas quietly comes from.
