```vega-lite
{
  "$schema": "https://vega.github.io/schema/vega-lite/v5.json",
  "data": {"values": [
    {"day": "Mon", "pages": 3}, {"day": "Tue", "pages": 7}, {"day": "Wed", "pages": 5}
  ]},
  "mark": "bar",
  "encoding": {
    "x": {"field": "day", "type": "ordinal", "sort": null},
    "y": {"field": "pages", "type": "quantitative"}
  }
}
```
