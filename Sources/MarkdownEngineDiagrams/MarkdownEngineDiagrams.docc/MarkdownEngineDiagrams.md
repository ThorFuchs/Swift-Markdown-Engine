# ``MarkdownEngineDiagrams``

Draw fenced diagrams with Swift Diagram Engine.

## Overview

``DiagramRuntimeProvider`` draws Mermaid, PlantUML, Graphviz, Vega-Lite, ECharts and the other languages of Swift
Diagram Engine as SVG and PDF. The renderers need an Apple platform. Elsewhere the source of the diagram stays in the
document and a diagnostic says why. The module needs the package trait `Diagrams`, which is on by default.

A block with the word `diagram` holds a diagram document: JSON with data and how to show it. The Diagram Engine
computes and draws it, from the first version that has this language.

## Topics

### Drawing

- ``DiagramRuntimeProvider``
