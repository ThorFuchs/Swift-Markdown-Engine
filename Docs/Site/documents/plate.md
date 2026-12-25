---
title: Heat in a Thin Plate
subtitle: How long three metals stay warm
author: Materials Laboratory
date: 12 May 2026
lang: en
---

# Question

How fast does a hot plate cool when both faces are held at room temperature? The **series solution**
of the heat equation answers it for any metal.[^setup]

> [!NOTE]
> All values refer to $T_0 = 293\,\mathrm{K}$ and normal pressure.

## Model

The temperature $u(x,t)$ follows the heat equation with the diffusivity
$\alpha = \frac{\lambda}{\rho c_p}$:

$$
\frac{\partial u}{\partial t} = \alpha \nabla^2 u
$$

For a plate of thickness $d$ the solution is a sum of decaying sine waves:

$$
u(x,t) = \sum_{n=1}^{\infty} b_n \sin\left(\frac{n\pi x}{d}\right)
e^{-\alpha \left(\frac{n\pi}{d}\right)^2 t}
$$

![Temperature across the plate at four times](images/plate.png "Each curve is flatter than the one before")

## Three metals

| Metal           | $\lambda$ in W/(m·K) | Density in g/cm³ | Half-life |
| :-------------- | -------------------: | :--------------: | --------: |
| Copper          |                  401 |       8.96       |     0.5 s |
| Aluminium       |                  237 |       2.70       |     0.6 s |
| Stainless steel |                   15 |       7.90       |    16.6 s |

After a moment only the first term is left, and it halves at a steady rate. The diffusivity is one
line of code:

```swift
/// Thermal diffusivity in square metres per second.
func diffusivity(lambda: Double, density: Double, heat: Double) -> Double {
    lambda / (density * heat)   // $\alpha$ stays literal here
}
```

## Next steps

- [x] Solve the plate with two cold faces
- [x] Compare three metals
- [ ] Insulate one face and solve again

[^setup]: Computed for plates of 30 mm that start at 80 °C, with the temperature in the middle.
