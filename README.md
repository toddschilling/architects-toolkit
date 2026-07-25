# Architect's Notebook

Articles and notes on software architecture — opinions, trade-offs, and decision records.

## Layout

- `articles/` — long-form articles, organized by topic
- `scripts/` — small utilities for maintaining this repo

## Scripts

### `scripts/md-to-pdf.sh`

Converts one or more markdown articles to PDF. Requires [pandoc](https://pandoc.org/installing.html) and a PDF engine (e.g. a LaTeX distribution such as MacTeX/BasicTeX, or wkhtmltopdf).

```
scripts/md-to-pdf.sh articles/event-streaming/schemas-as-code.md
scripts/md-to-pdf.sh articles/event-streaming/*.md
```

## Articles

### [Event Streaming](articles/event-streaming/)

A five-part series following a fictional company, Grow Co., through adopting and scaling event-driven architecture — from choosing pub/sub in the first place, to designing topics and messages, to managing schemas as a first-class contract, to bridging slow reactions to a task queue. See the [series README](articles/event-streaming/README.md) for the full reading order and summaries.

1. [The Messaging Toolbox: How SaaS Platforms Evolve From REST to Realtime](articles/event-streaming/messaging-architectures-evolution.md)
2. [Coupled in the Wrong Direction: What Pub/Sub Actually Fixes](articles/event-streaming/coupled-in-the-wrong-direction.md)
3. [Designing Topics and Messages That Scale With the Org](articles/event-streaming/designing-topics-and-messages.md)
4. [Schemas as Code: Managing the Contract Before It's Broken](articles/event-streaming/schemas-as-code.md)
5. [Fast Events, Slow Work: Bridging Pub/Sub to Long-Running Tasks](articles/event-streaming/bridging-events-to-long-running-work.md)
