# Coupled in the Wrong Direction: What Pub/Sub Actually Fixes

Grow Co. is a business-to-business (B2B) Software as a Service (SaaS) platform — the name is meant literally. Companies buy it so their employees can grow: course catalogs, learning paths, certifications, a skills graph that tracks what someone actually knows, manager dashboards, and, more recently, the AI assistant we talked through in the last article. We left Grow Co. with a working sense of when to reach for request/response, queues, pub/sub, and realtime streaming. This piece is about sitting with one of those tools a while longer, because I think it's the one most often reached for without quite understanding what problem it solves.

## A fact that six services care about

Somewhere in Grow Co.'s growth, a learner finishes a course. Call this `CourseCompleted`. It sounds like a small, contained event, but look at how many parts of the business actually have a stake in it:

- **Certification** wants to know whether this completion unlocks a badge.
- **Skills Graph** wants to update the learner's proficiency map.
- **Manager Dashboard** wants to roll it into the team's completion stats.
- **Notifications** wants to congratulate the learner.
- **The AI Assistant** wants to update what it knows about this learner, so it can answer questions about their progress.
- **Analytics** wants it for engagement reporting.

Six consumers, one fact. That's not a contrived number — it's a fairly ordinary shape once a platform matures past its first few services. And it raises an honest question worth pausing on: whose job is it to make sure all six of them find out?

## The instinct that gets you into trouble

The obvious answer, the one most engineers reach for first, is that the Enrollment service — the one that knows the course just finished — should tell them. So it does. It calls Certification. It calls Skills Graph. It calls Manager Dashboard. And so on.

I want to be fair to this instinct, because it's not a bad one — it's just incomplete. It works. It's simple to trace. And for a system with three or four services, it's honestly a reasonable way to build things; I wouldn't tell an early-stage team to avoid it. The trouble is what happens as it scales. Every new team that wants to react to a course completion now has to convince the Enrollment team to add one more outbound call. Enrollment's code, which should really only be responsible for recording that a course was finished, ends up holding a growing list of everyone else's business logic dependencies. And the failure mode is uncomfortable: if the call to Manager Dashboard times out, does the whole completion fail? Does Enrollment retry indefinitely? Neither answer feels right, because neither piece of behavior actually belongs to Enrollment in the first place.

## "Just make it async" doesn't fix what you think it fixes

The next instinct, once that pain shows up, is usually to reach for a queue. Instead of calling each service directly, Enrollment drops a message on a queue for each one, and lets a worker pick it up on the other end. This genuinely helps with one thing: Enrollment no longer has to wait on Manager Dashboard's response, and a slow consumer can't slow down enrollment itself.

But I'd ask you to look closely at what didn't change. Enrollment's code still has to know that Certification, Skills Graph, Manager Dashboard, Notifications, the AI Assistant, and Analytics all exist. It still has to be modified every time a seventh consumer shows up. It's still, in every meaningful sense, coupled to six other services — just coupled to them asynchronously instead of synchronously. The dependency didn't go away. It just stopped blocking.

This is worth sitting with, because it's easy to conflate "asynchronous" with "decoupled." They're not the same thing. A queue changes *when* work happens. It doesn't change *who has to know about whom*.

## The direction of the coupling is the actual defect

Here's the part I think is easy to miss, and it's the reason I wanted to write this piece at all: it's not just that Enrollment is coupled to six services. It's that the coupling runs in the wrong direction.

Think about who has a legitimate business reason to know about whom. Certification, by the nature of its job, already needs to know what a course completion looks like — it can't decide whether a badge is earned without that information. Skills Graph, Manager Dashboard, and the rest are in the same position: their job is inherently about reacting to what happens elsewhere. Depending on Enrollment is, for them, simply true to what they do.

Enrollment, on the other hand, has no similar reason to know about Certification's badge rules, or Manager Dashboard's reporting needs, or that an AI Assistant exists at all. Its job is to record that a course was completed. Full stop. Yet in both the direct-call and the queue version, it's Enrollment's code that has to hold a reference to every one of those consumers. The team responsible for the simplest, most stable piece of the system ends up carrying the integration burden for everyone downstream of it.

## What changes when Enrollment simply announces

A pub/sub approach — Enrollment publishing a `CourseCompleted` fact to a topic, with no idea who, if anyone, is listening — inverts this. Certification subscribes because it needs to. Skills Graph subscribes because it needs to. If a seventh team joins next quarter and wants in on course completions, they subscribe too, and Enrollment's code doesn't change at all — not a new call, not a new queue, not a code review from the Enrollment team.

It's a small shift in wording — "announce" instead of "notify" — but I think it's the whole idea. Enrollment stops being responsible for who cares. It just states a fact about what happened, and the responsibility for reacting moves to whoever actually has a reason to react. The coupling now points the way I'd argue it always should have: consumers depend on producers, not the other way around.

Put in terms of integration points, roughly: six direct calls or six queues cost Enrollment six pieces of outbound logic, and that number keeps growing with every new consumer. One topic costs Enrollment one publish statement, regardless of whether it has one subscriber or twenty.

## Where I'd stay honest about the limits

I don't think this makes pub/sub a clean solution to every coupling problem, and I'd be skeptical of an article that claimed otherwise. A few things it doesn't hand you for free:

- **Someone still owns the contract.** Enrollment now owns the shape of `CourseCompleted` the way an API owner owns a contract. Subscribers build against it, so it can't change carelessly — the coordination cost didn't disappear, it moved from "who do I call" to "what does this event mean and how stable is its shape."
- **Debugging gets less linear.** In the direct-call version, a stack trace tells you the whole story. With six independent subscribers reacting on their own schedules, understanding "what happened after this course completed" means looking in six places instead of one call chain. That's a real cost, and worth being honest with a team about before they adopt this pattern.
- **Consistency loosens.** Manager Dashboard's numbers might lag Enrollment's by a few seconds, or occasionally longer under load. For a badge notification, that's fine. For some kinds of state, it genuinely isn't, and that's a judgment call each subscriber has to make, not something the pattern resolves for you.

None of that erases the benefit — I still think the coupling-direction problem is real and pub/sub is the right answer to it far more often than not, in a system with Grow Co.'s shape. But I'd rather a team adopt this with eyes open about what it costs than adopt it because it sounded modern.

## Where this leaves us

I keep coming back to the same underlying question whenever I look at a service mesh that's grown past the point anyone fully understands: not "is this synchronous or asynchronous," but "who is being forced to know about whom, and does that direction actually make sense for their jobs." Queues answered a real problem — they just weren't answering this one. Pub/sub is, I think, the tool that's actually built for it. Whether that's the *complete* answer for any given team's system is still worth arguing about honestly, case by case — and that's probably a healthy place to leave it.
