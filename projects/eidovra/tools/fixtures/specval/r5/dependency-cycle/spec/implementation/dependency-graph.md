# Dependency graph

## 5. Work package table

| WP | Name | Layer | Requirements | Depends on (packages) | Noema tasks | Gate tests |
|---|---|---|---|---|---|---|
| WP-01 | Alpha | L0 | 2 | WP-02 | none | 2 |
| WP-02 | Beta | L0 | 1 | WP-01 | none | 1 |
| WP-03 | Gamma | L0 | 1 | none | none | 1 |

Requirement total: 4 (the requirements of the fixture).

## 10. Completion gates

| Gate | Packages | Condition |
|---|---|---|
| G0 Alpha | WP-01, WP-02 | The fixture gate. |
| G1 Beta | WP-03 | The fixture gate. |

