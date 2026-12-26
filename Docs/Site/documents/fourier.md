---
title: Fourier Series in Two Pages
subtitle: Lecture 7
author: Analysis II
date: Summer term 2026
lang: en
---

# Waves are enough

Every reasonable periodic function is a sum of sines and cosines.[^fourier] Write $\gdef\inner#1#2{\langle #1, #2 \rangle}$
$\inner{f}{g}$ for the inner product:

$$
\inner{f}{g} = \frac{1}{\pi} \int_{-\pi}^{\pi} f(x)\, g(x)\, dx
$$

The functions $\sin nx$ and $\cos nx$ are orthonormal for $n \ge 1$, so the coefficients are projections:

$$
\begin{aligned}
a_n &= \inner{f}{\cos nx}, \\
b_n &= \inner{f}{\sin nx}.
\end{aligned}
$$

## A square wave

Take a function that jumps between two values:

$$
f(x) = \begin{cases} 1 & 0 < x < \pi \\ -1 & -\pi < x < 0 \end{cases}
$$

It is odd, so every $a_n$ vanishes. Only odd $n$ are left:

$$
f(x) = \frac{4}{\pi} \sum_{k=0}^{\infty} \frac{\sin\bigl((2k+1)x\bigr)}{2k+1} \tag{1}
$$

![Partial sums with 1, 3 and 15 terms](images/square-wave.png)

> [!CAUTION]
> Near the jump every partial sum overshoots by about 9 % of the jump. More terms make the peak narrower, not lower.

## In matrix form

With $N$ samples the coefficients come from one matrix product:

$$
\begin{pmatrix} c_0 \\ c_1 \\ \vdots \\ c_{N-1} \end{pmatrix}
= \frac{1}{N}
\begin{pmatrix}
1 & 1 & \cdots & 1 \\
1 & \omega & \cdots & \omega^{N-1} \\
\vdots & \vdots & \ddots & \vdots \\
1 & \omega^{N-1} & \cdots & \omega^{(N-1)^2}
\end{pmatrix}
\begin{pmatrix} f_0 \\ f_1 \\ \vdots \\ f_{N-1} \end{pmatrix},
\qquad \omega = e^{-2\pi i / N}
$$

| Terms | Highest value | Root mean square error |
| ----: | ------------: | ---------------------: |
|     1 |          1.27 |                   0.44 |
|     3 |          1.19 |                   0.26 |
|    15 |          1.18 |                   0.12 |

[^fourier]: Joseph Fourier claimed this in 1807. The proof took the rest of the century.
