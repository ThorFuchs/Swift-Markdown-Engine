---
title: Harbour Ferry Tickets
subtitle: Design note for the offline release
author: Mobile Team
date: 3 June 2026
lang: en
---

# Goal

Passengers buy a ticket on the pier, lose the signal on the water and still show a **valid ticket**
at the gate. This note describes how the app gets there.

> [!IMPORTANT]
> A ticket is valid because of its signature. The gate never asks the network.

## Buying a ticket

```mermaid
flowchart LR
  Choose[Choose a route] --> Pay{Paid?}
  Pay -- yes --> Sign[Sign ticket]
  Pay -- no --> Choose
  Sign --> Store[Store on phone]
```

The signature covers the route, the day and a counter. The gate checks it in this order:

```mermaid
sequenceDiagram
  participant P as Phone
  participant G as Gate
  P->>G: Signed ticket
  G->>G: Check signature and day
  G-->>P: Open, counter 7
```

## Load at the pier

```vega-lite
{
  "$schema": "https://vega.github.io/schema/vega-lite/v5.json",
  "width": 420, "height": 180,
  "data": {"values": [
    {"hour": "06", "tickets": 120}, {"hour": "08", "tickets": 480},
    {"hour": "10", "tickets": 260}, {"hour": "12", "tickets": 310},
    {"hour": "14", "tickets": 280}, {"hour": "16", "tickets": 390},
    {"hour": "18", "tickets": 520}, {"hour": "20", "tickets": 150}
  ]},
  "mark": {"type": "bar", "cornerRadiusEnd": 3},
  "encoding": {
    "x": {"field": "hour", "type": "ordinal", "title": "Hour"},
    "y": {"field": "tickets", "type": "quantitative", "title": "Tickets sold"}
  }
}
```

## Decisions

| Question            | Decision                | Reason                          |
| :------------------ | :---------------------- | :------------------------------ |
| Where is the key?   | In the secure enclave   | It never leaves the phone       |
| How long is it valid? | One day               | A lost phone does little damage |
| What if time is wrong? | The gate's clock wins | Phones can be set back          |

1. Ship signing behind a switch.
2. Run two weeks with staff.
   - Count refused tickets.
   - Compare with the paper queue.
3. Open it to everyone.
