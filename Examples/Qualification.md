---
title: Wärmeleitung in dünnen Platten
author: Labor für Werkstoffe
lang: de
---

# Wärmeleitung in dünnen Platten

Dieser Bericht prüft den Dokumentcompiler mit einem realistischen Dokument:
Umlaute (Ä, Ö, Ü, ß), *Betonung*, **Fettdruck**, ~~gestrichen~~, `Code`,
ein [Verweis][fourier] und eine Fußnote.[^messung]

> [!NOTE]
> Alle Werte gelten bei $T_0 = 293\,\mathrm{K}$ und Normaldruck.

## 1 Grundgleichung

Die Temperatur $u(x,t)$ folgt der Wärmeleitungsgleichung mit der
Temperaturleitfähigkeit $\alpha = \frac{\lambda}{\rho c_p}$:

$$
\frac{\partial u}{\partial t} = \alpha \nabla^2 u
$$

Für eine Platte der Dicke $d$ gilt die Reihenlösung

$$
u(x,t) = \sum_{n=1}^{\infty} b_n \sin\!\left(\frac{n\pi x}{d}\right) e^{-\alpha \left(\frac{n\pi}{d}\right)^2 t}
$$

mit den Koeffizienten $b_n = \frac{2}{d}\int_0^d f(x)\sin\frac{n\pi x}{d}\,dx$.

### 1.1 Randbedingungen

$$
\begin{aligned}
u(0,t) &= 0, \\
u(d,t) &= 0, \\
u(x,0) &= f(x).
\end{aligned}
$$

Die Steifigkeitsmatrix des diskreten Modells:

$$
K = \begin{pmatrix} 2 & -1 & 0 \\ -1 & 2 & -1 \\ 0 & -1 & 2 \end{pmatrix},
\qquad
\operatorname{sgn}(x) = \begin{cases} 1 & x > 0 \\ 0 & x = 0 \\ -1 & x < 0 \end{cases}
$$

Die Messreihe als Formel-Tabelle mit Spaltenlinie:

$$
\begin{array}{l|r}
t \text{ in s} & u \text{ in °C} \\
0 & 80 \\
10 & 52
\end{array}
$$

![Aufbau der Platte](Images/platte.png "Versuchsaufbau")

## 2 Messwerte

| Werkstoff | $\lambda$ in W/(m·K) | Dichte | Bemerkung |
| :-------- | -------------------: | :----: | --------- |
| Kupfer    |                  401 |  8,96  | Referenz  |
| Aluminium |                  237 |  2,70  | —         |
| Edelstahl |                   15 |  7,90  | `1.4301`  |

- [x] Probe vorbereitet
- [x] Sensor kalibriert
- [ ] Langzeitmessung

1. Platte einspannen
2. Heizung auf $P = 5\,\mathrm{W}$ stellen
   - Leistung prüfen
   - Zeit notieren
3. Abklingen messen

## 3 Ablauf

```mermaid
flowchart LR
  Probe[Probe] --> Heizen[Heizen]
  Heizen --> Messen{Stabil?}
  Messen -- ja --> Auswerten[Auswerten]
  Messen -- nein --> Heizen
```

```mermaid
sequenceDiagram
  participant S as Sensor
  participant L as Logger
  S->>L: Temperatur
  L-->>S: Quittung
```

```dot
digraph G {
  rankdir=LR;
  Kupfer -> Aluminium -> Edelstahl;
}
```

```plantuml
@startuml
actor Laborant
Laborant -> Ofen: einschalten
Ofen --> Laborant: bereit
@enduml
```

```vega-lite
{
  "$schema": "https://vega.github.io/schema/vega-lite/v5.json",
  "data": {"values": [
    {"t": 0, "u": 80}, {"t": 10, "u": 52}, {"t": 20, "u": 34}, {"t": 30, "u": 22}
  ]},
  "mark": "line",
  "encoding": {
    "x": {"field": "t", "type": "quantitative", "title": "Zeit in s"},
    "y": {"field": "u", "type": "quantitative", "title": "Temperatur in °C"}
  }
}
```

## 4 Auswertung

```swift
func alpha(lambda: Double, rho: Double, cp: Double) -> Double {
    lambda / (rho * cp) // $x^2$ bleibt hier wörtlich
}
```

Inline-Formeln mit gleichem Text an zwei Stellen: $x^2$ und noch einmal $x^2$.
Ein Dollarbetrag wie 5 \$ bleibt Text.

---

## Quellen

[fourier]: https://de.wikipedia.org/wiki/W%C3%A4rmeleitungsgleichung "Wärmeleitungsgleichung"
[^messung]: Gemessen mit einem Typ-K-Thermoelement, Unsicherheit ±0,5 K.
