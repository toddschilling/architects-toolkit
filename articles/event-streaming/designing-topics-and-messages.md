# Designing Topics and Messages That Scale With the Org

We've spent two articles now on *when* to reach for pub/sub and *why* it fixes the direction-of-coupling problem that queues and direct calls don't. This one assumes you've made that call already, and asks a quieter but longer-lived question: once Grow Co. has fifty topics instead of five, which of today's decisions will still look reasonable, and which will have quietly become a mess nobody wants to touch? A topic and its message shape tend to outlive almost everything else in a system — the services publishing and consuming them get rewritten, but the contract between them is what everyone else built against. It's worth treating that contract with more care than it usually gets.

## What actually belongs in a message

The first instinct, once Enrollment is publishing `CourseCompleted` events, is often to put as much as possible into the message — the course details, the learner's full profile, maybe the whole enrollment record — on the theory that subscribers shouldn't have to call back to ask for more. I understand the instinct, but I'd resist it. A message that tries to be a complete, denormalized snapshot of everything a subscriber might ever want tends to age badly: it grows every time any subscriber needs one more field, it forces Enrollment to know about data that isn't really its job to own, and it quietly duplicates data that's now stale the moment it's published.

The middle ground I've found works well in practice is a message that answers two things clearly: *what happened*, and *which resource it happened to* — enough identifying and contextual detail for most subscribers to act without a follow-up call, plus a reference (an identifier, a link) back to the resource itself for anyone who genuinely needs more. A `CourseCompleted` event probably should carry the learner ID, the course ID, and the completion timestamp. It probably shouldn't carry the learner's entire training history or the full course curriculum — those belong to the services that own them, and a subscriber that truly needs that depth can ask for it directly.

## Large payloads: store it, reference it

Every so often, a genuine case comes up for a large payload — a generated certificate document, a video transcript, a bulk export. The instinct to just put it in the message is understandable, but message brokers are built to move large volumes of small facts quickly, not to shuttle megabytes of binary content — and a broker's storage isn't priced or provisioned like a file store, has retention limits, and hits every subscriber with that payload whether they need it or not.

The pattern I'd point to here is usually called a **claim check**: store the actual content somewhere it's supposed to live — a blob store, a document database, a file system — and publish an event carrying only a reference to it, plus the metadata a subscriber would need to decide whether to fetch it at all. A `CertificateGenerated` event doesn't need the certificate's PDF bytes; it needs the learner ID, the certification ID, and a link to where the document lives. The subscribers who need the actual file fetch it once, directly, from the system built to serve it well.

## Naming topics: follow the resource, not the action

This is where I think the most durable decisions live, and it's worth being deliberate. If a topic corresponds to a resource — the same way a REST path does — then anyone who already understands Grow Co.'s service boundaries can guess a topic's name without being told, the same way they could guess a REST path. That's a bigger deal than it sounds like at first, because it means the naming convention teaches the org's service structure just by existing.

Concretely, a topic name should carry:

- **Visibility** — `public` or `private`
- **Group** — the broader service group that owns it (e.g. `learning`)
- **Service** — the specific service (e.g. `enrollment`)
- **Resource** — the resource the topic represents (e.g. `courses`)
- **Version** — the contract version (e.g. `v1`)

That gives a fixed, five-segment shape: `{visibility}.{group}.{service}.{resource}.{version}` — for example, `public.learning.enrollment.courses.v1`.

A few things worth noting about this shape:

**The action lives in the message, not the name.** It's tempting to create `courses.completed`, `courses.created`, `courses.updated` as separate topics, and I don't think that instinct is unreasonable — but in practice, a subscriber who cares about one lifecycle action on a resource very often cares about the others too. A service tracking a learner's skills graph off course completions is quite likely to also care about a correction (`CourseUpdated`) or a retraction (`CourseDeleted`), because all three are really the same underlying question: *is my copy of this resource still accurate?* Splitting them into separate topics doesn't remove that coupling, it just spreads a subscriber's true dependency across three subscriptions that almost always travel together anyway — while multiplying the number of topics the org has to catalog, secure, and document. An unwanted event is a cheap conditional to skip; an unwanted topic is a permanent fixture nobody wants to be the one to delete. One topic per resource, with an `eventType` or `action` field inside the message, keeps topic count proportional to the number of resources instead of resources times actions.

**Every topic has the same number of segments.** This sounds like a small stylistic point, but it's what turns a naming convention into something tooling can actually depend on. If every topic is exactly `{visibility}.{group}.{service}.{resource}.{version}`, then an access-control policy can match on `private.*` without exceptions, a monitoring dashboard can group by the second segment to show everything a service group owns, and a discovery tool can be built around fixed positions instead of a pile of special cases. A scheme that's sometimes four segments and sometimes six can't be queried this reliably, and I think that reliability is worth protecting even when a particular topic doesn't seem to need it.

## Versioning: in the topic name, not just the schema registry

A schema registry that enforces backward-compatible changes — new optional fields, no removals, no type changes — should handle the overwhelming majority of a topic's evolution. Most of a topic's lifetime should involve zero version churn; `public.learning.enrollment.courses.v1` should just quietly get richer over time, with old and new consumers both continuing to work without any coordination.

Where I've landed, though, is that the version still belongs in the topic name itself, reserved for the rare case where a resource's shape genuinely, incompatibly changes. My reasoning here is less about mirroring REST and more about a real structural difference between the two: a REST client pulls, so an old client can keep calling `/v1/courses` indefinitely while a server decides how to handle both shapes internally. A pub/sub subscriber doesn't pull — it's handed whatever gets published, on the producer's schedule, with no way to ask for the old shape. A schema registry can keep a single version compatible, but it can't invent a way for an existing subscriber to opt out of an incompatible new shape arriving on the topic it's already subscribed to. A new topic name — `public.learning.enrollment.courses.v2` — is what actually gives subscribers that choice: v1 keeps flowing untouched for whoever still needs it, v2 exists alongside it, and each subscriber upgrades on its own schedule rather than on a shared cutover date everyone has to hit at once.

## Public and private topics

Not every use of pub/sub needs to clear the bar of a stable, cross-team contract. Sometimes a single service — or a small, tightly related group of services — wants to use a topic purely as internal plumbing, with a shape that's still being figured out. I think that's a legitimate thing to allow, as long as it's named honestly: a `private` topic is real infrastructure, not a workaround, and it lets a team move quickly without the compatibility discipline a cross-team contract requires — right up until another team wants to subscribe, at which point it graduates to `public` and takes on that discipline for real. Putting `public`/`private` as the very first segment means that graduation is visible in the name itself, rather than being an unwritten understanding that everyone hopes still holds a year later.

## A shorter list of other habits worth keeping

A few more that don't need as much unpacking, but I'd still call out explicitly:

- **Events describe something that already happened.** `CourseCompleted`, not `CompleteCourse`. An event is a fact about the past, not an instruction — that discipline is what keeps a producer from accidentally telling subscribers what to do with the information.
- **Consumers should expect to receive a message more than once.** Most pub/sub systems guarantee a message arrives *at least* once, not exactly once. A consumer that isn't idempotent — that isn't safe to process the same `CourseCompleted` event twice — will eventually double-count something, and it's much cheaper to build that safety in from the start than to retrofit it after the fact.
- **Ordering guarantees are usually per-key, not global.** If a topic needs strict ordering — course completions for one learner shouldn't be processed out of order, say — that's typically achievable within a single partition key, but expecting the whole topic to stay globally ordered as volume grows is usually a losing bet. It's worth being honest with a team about which ordering guarantee they actually need before they assume they have it.
- **Retention should match the reason the topic exists.** A topic feeding real-time subscribers might only need to retain messages for a few days; a topic acting as a system of record for replay or recovery might need weeks or more. Defaulting every topic to the same retention window, in either direction, usually means paying for storage nobody needs or losing history somebody eventually wanted.

## Where this leaves us

None of this is really about pub/sub as a technology — it's about the fact that a topic and a message shape are a contract the moment a second team depends on them, whether or not anyone declared it as one. I've found the discipline that serves an org best is the one that scales without anyone having to remember a special case: name topics like resources, keep the action inside the message, version only when the shape truly breaks, and give teams an honest, sanctioned way to move fast privately before they're asked to commit to something public. I don't think this is the only reasonable design — a schema registry alone can carry a lot of this weight for a team willing to build the tooling around it — but it's the shape I keep coming back to, because it's the one I've seen still make sense two years and thirty topics later.
