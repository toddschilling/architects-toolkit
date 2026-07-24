# The Messaging Toolbox: How SaaS Platforms Evolve From REST to Realtime

Messaging patterns in software systems have tended to accumulate as previous patterns run into constraints they were never designed to handle. Typically, applications don't start with Kafka clusters and WebSocket gateways — they start with a straightforward Application Programming Interface (API), and a new pattern usually only gets added once a genuinely new kind of problem shows up that the current toolbox can't answer. That's different from the old pattern failing outright or getting torn out — it just means the system now has more than one kind of problem to solve, and each one deserves the tool built for it.

That evolution is easier to follow as a story than as a catalog. So rather than listing technologies, this walks through the life of a fictional SaaS company — call it Grow Co. — as it grows from a simple web portal into a platform that also needs to support a modern AI chat experience. At each point, a real limitation is what motivates the next tool. By the end, the goal is a working sense of *when* to reach for each one, not just a definition of what it does.

## The Request/Response Era

Grow Co. launches with a web portal: users log in, view dashboards, update settings, manage billing. Under the hood, this is almost entirely Representational State Transfer (REST) or gRPC Remote Procedure Calls (gRPC) — the client asks a question, the server answers, done. It's a pattern most engineers already understand intuitively, since it mirrors an ordinary phone call: you ask, you wait, you get a response before moving on.

For a young product, this is usually exactly right. It's simple to build, simple to debug, and simple to reason about — one request maps to one response, and a failure is immediately visible to whoever made the call.

**The crack:** the team adds a "send a welcome email when someone signs up" feature. The easiest way to build it is to call the email provider directly, inside the signup request itself. That works fine in a demo. In production, it quietly means signup — arguably the single most important request in the whole app — is now only as fast and as reliable as the email provider. When that provider is slow, signups are slow. When it's down, signups fail, even though nothing about "creating a user" actually failed.

This is usually the first sign that not everything belongs in a synchronous request. Some work genuinely needs to happen, but doesn't need to happen *right now, in front of the user*. Note what's actually being fixed here: it's not that REST was the wrong choice for the dashboard, billing, or login flows — those stay exactly as they are. It's that one specific job, sending an email, never belonged in a synchronous call to begin with. The fix is adding a second tool for that one job, not replacing the first.

## Queues — Decoupling Work From Requests

A reasonable fix here is a message queue. Instead of calling the email provider inline, the signup request drops a small job — "send this welcome email" — onto a queue, and a separate worker process picks it up and handles it whenever it can, retrying on failure without holding up the user.

This is often the point where a system develops its first real asynchronous muscle. A queue is, at its core, a to-do list for background work: one producer creates a task, and one consumer (or a pool of interchangeable workers) eventually completes it. It tends to be a good fit for anything slow, unreliable, or safely delayable — sending emails, generating PDFs, processing an upload, retrying a flaky third-party call, running a nightly report.

The mental model worth keeping: a queue connects a task to *a* worker, not to *everyone who might care*. It's built for "someone needs to do this job," not "many parties need to know this happened."

**The crack:** as the product grows, more and more things need to react to a signup. Analytics wants to record it. The provisioning system wants to spin up a trial workspace. Sales wants a notification for high-value signups. Each of these tends to get bolted onto the signup flow as another queue send. The signup service — which should really only care about creating a user — now has to know about analytics, provisioning, and sales tooling, and every new consumer means touching that same code again. Without meaning to, the team has recreated tight coupling, just with an asynchronous accent.

This is one of the few points in Grow Co.'s story where something genuinely gets migrated rather than added: the "tell other systems a signup happened" job moves off the queue and onto the new pattern below, because pub/sub simply fits that job better than the tool that happened to be available at the time. The queue itself doesn't go anywhere — it keeps handling the welcome email and every other one-worker, one-task job just as before.

## Pub/Sub and Event Streaming — Broadcasting Facts

A better fix is to stop telling the signup service *who* needs to know, and instead have it simply announce *what happened*: a `UserSignedUp` event. Anyone who cares — analytics, provisioning, sales notifications, or something added two years from now — subscribes independently. The signup service doesn't need to know or care who's listening, or how many listeners there are.

This is the shift from queues to publish/subscribe (pub/sub), and at larger scale, to log-based event streaming with tools like Kafka. The distinction from a queue is really about audience: a queue hands a task to one worker, while a pub/sub topic broadcasts a fact to any number of independent subscribers, each free to interpret it however their own domain requires.

This is also usually where a maturing system starts to formalize a few habits worth calling out, since "just publish an event" quietly becomes core infrastructure once enough of the business depends on it:

- **Events tend to work best as facts, not instructions.** `UserSignedUp` describes something that already happened — it doesn't tell any particular service what to do about it.
- **The producer generally owns the contract.** The signup service defines what a `UserSignedUp` event looks like, and that shape becomes something other teams build against, so it needs to change carefully and predictably — not unlike a public API.
- **Not everything belongs on the same channel.** Internal, one-team communication and organization-wide business facts usually deserve different levels of structure and governance, even if they happen to travel over the same underlying broker.

It's worth pausing on a temptation that tends to show up right around here. Once pub/sub is in place, it's natural to look at the existing queues doing background work and wonder whether one system could replace both. In practice, that usually causes trouble, because the two are built to be good at different things. Pub/sub is built for moving a high volume of messages out to many components quickly. A queue is built to be a reliable delivery mechanism, making sure one particular task gets picked up and completed by one and only one worker. A reasonable rule of thumb: pub/sub is for announcing that something happened, while queues are for making sure a specific piece of work actually gets done.

**The crack:** none of this reaches the browser. Pub/sub and event streams are built for backend services talking to other backend services — they have no real concept of "a specific person is looking at a screen right now and needs to see something the instant it happens." That gap doesn't matter yet, because nothing in the product needs it. Until it does. Notice this crack isn't about pub/sub failing at its job — it's still doing exactly what it should for every backend-to-backend fact it carries. It's that a new kind of problem has shown up that none of the existing tools were built for, which calls for adding one, not replacing three.

## The AI Chat Mandate — Realtime, Bidirectional Messaging

Years pass. Grow Co. has scaled comfortably on REST, queues, and pub/sub, all three still doing the job they were originally added for — and none of it has required holding a connection open. Every interaction has followed roughly the same shape: load a page, get an answer, move on.

Then leadership decides the product needs an AI assistant built into the portal — chat with an AI that can answer questions, pull data, and hold a conversation. This one feature tends to surface a category of problem the team hasn't had to solve before, for two fairly distinct reasons:

1. **Streaming output.** A response from a Large Language Model (LLM) isn't computed instantly and returned whole — it's generated token by token, and users have come to expect it to appear progressively, the way it does in most modern AI chat interfaces. An ordinary request/response call can't do this gracefully; the browser needs the server to keep pushing small updates over the same connection as they become available. This is a natural home for **Server-Sent Events (SSE)** — a lightweight, one-directional stream from server to client, well suited to exactly this "keep me updated as the answer generates" pattern.

2. **Bidirectional, persistent conversation.** If the chat is multi-turn, supports typing indicators, or lets more than one person watch the same conversation update live, one-directional streaming usually isn't enough — the client also needs to push information back (a new message, a "user is typing" signal) without opening a new request each time. That tends to call for a **WebSocket**: a persistent, two-way channel that stays open for the life of the session.

Worth noting: this new realtime layer doesn't really replace anything that came before — it sits on top of it. A new chat message can still be published internally as an event, much like the events introduced earlier, which triggers the AI worker to process it in the same way any background job would be handled. The response is then streamed back out to the browser over SSE or a WebSocket. The realtime layer's job stays fairly narrow: bridging the backend's event-driven world to a live, connected browser session — not much more than that.

## The Toolbox, Not a Checklist

Laid end to end, these four patterns map to four distinct questions, and recognizing *which question you're actually facing* is most of the battle — not which one is newest, or which one should replace the others:

| The question it answers | The tool |
|---|---|
| "I need an immediate answer to a specific question." | Request/response (REST/gRPC) |
| "I need this work done, but not necessarily right now, by anyone available." | Message queue |
| "I need to announce that something happened, without knowing who cares." | Pub/sub or event streaming |
| "I need to keep pushing live updates to a specific, connected user." | WebSockets / SSE |

None of these architectures really made the earlier ones obsolete, and adopting one was never really about migrating off the last one. Grow Co. still uses plain REST calls for its dashboards, queues for background jobs, and pub/sub to keep its services loosely coupled — the AI chat feature simply added a new tool to a toolbox that already existed, because it introduced a genuinely new kind of problem: a person, waiting, watching a screen update in real time. In a mature system, all four are usually running at once, side by side, each one handling the specific shape of messaging it's actually good at. The rare exception — like the earlier move from queue to pub/sub for signup notifications — happens only when the right tool for a job wasn't yet in place, and even then, it's one narrow piece of functionality moving, not a wholesale changeover.

That's arguably the real skill worth building as an engineer or an architect: not memorizing what Kafka or WebSockets *are*, but getting better at recognizing the shape of the problem in front of you clearly enough to know which tool actually fits it.
