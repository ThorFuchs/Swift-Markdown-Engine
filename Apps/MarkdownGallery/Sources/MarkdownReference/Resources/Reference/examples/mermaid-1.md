```mermaid
flowchart LR
    Mix --> Rest --> Shape
    Shape --> Ready{Risen?}
    Ready -- yes --> Bake
    Ready -- no --> Rest
```
