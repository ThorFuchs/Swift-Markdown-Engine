```vega-lite
{
  "$schema": "https://vega.github.io/schema/vega-lite/v6.json",
  "data": { "values": [
    { "day": "Mon", "loaves": 12 },
    { "day": "Tue", "loaves": 18 },
    { "day": "Wed", "loaves": 9 }
  ] },
  "mark": "bar",
  "encoding": {
    "x": {
      "field": "day",
      "type": "nominal",
      "sort": null
    },
    "y": {
      "field": "loaves",
      "type": "quantitative"
    }
  }
}
```
