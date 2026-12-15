# ERF manifest JSON Schema (`erf.json`, ERF 1.0)

Owner: EXP. Identifiers: REQ-EXP-036 (reader rules are normative in `runtime-format.md` section 7), TEST-EXP-032.
Standard: JSON Schema draft 2020-12 (core and validation vocabularies). The root declares
`"$schema": "https://json-schema.org/draft/2020-12/schema"` (JSON Schema core, validation, and the
`$defs` keyword; citations in section 4).

Field meanings are in `runtime-format.md` and `rig-physics-scene.md`. This file fixes the JSON shape only.
Validation with this schema does not replace the semantic checks of `runtime-format.md` section 10 (references,
digests, byte lengths, PNG dimensions, invariants), which every loader runs.

## 1. Compatibility rules applied by the schema

- `additionalProperties` is not false anywhere in the schema. Unknown fields are ignored within a major version
  (`runtime-format.md` section 7.2). A writer emits only the fields defined here.
- An optional object field that is `None` in the Rust type is an absent key; `null` is never the value of an object field.
  The only `null` in the schema is an element of `layer_record.textures`, a `Vec<Option<u32>>` (ADR-0769).
- `buffers/NNNN.bin` and `textures/NNNN.png` are the only payload file names (runtime-format.md section 1 rule 2).
- `integrity.required` is `true` (runtime-format.md section 6.1); `element` has seven wire strings, including `i64le`.
- `required` lists the fields a reader of version 1.0 needs. Fields added in a later minor version are not in `required`
  of version 1.0.
- `version.major` is pinned to 1 by `const` in this schema. Readers for other majors use their own schema.
- Numbers are JSON numbers; 64-bit integers that may exceed `2^53 - 1` (`duration_us`, `bytes`, `count`) are
  encoded as JSON numbers in this schema because every value is below `2^53` by the limits of `rig-physics-scene.md`
  section 15 and `compile-pipeline.md` section 7. A value above `2^53 - 1` is a validation error (`finite` check).

## 2. Schema

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:eidovra:schema:erf:1.0",
  "title": "Eidovra Runtime Format manifest (erf.json), version 1.0",
  "type": "object",
  "required": [
    "format",
    "version",
    "conventions",
    "units",
    "integrity",
    "buffers",
    "textures",
    "sprites",
    "assets",
    "clips",
    "scenes"
  ],
  "properties": {
    "format": {
      "const": "eidovra.runtime"
    },
    "version": {
      "$ref": "#/$defs/version"
    },
    "required_extensions": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/name"
      },
      "default": []
    },
    "exporter": {
      "type": "string",
      "maxLength": 64
    },
    "conventions": {
      "$ref": "#/$defs/conventions"
    },
    "units": {
      "$ref": "#/$defs/units"
    },
    "integrity": {
      "$ref": "#/$defs/integrity"
    },
    "buffers": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/buffer"
      }
    },
    "textures": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/texture"
      }
    },
    "palettes": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/palette"
      },
      "default": []
    },
    "sprites": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/sprite"
      }
    },
    "assets": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/asset"
      }
    },
    "clips": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/clip"
      }
    },
    "scenes": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/scene"
      }
    },
    "diagnostics": {
      "type": "array",
      "items": {
        "type": "string",
        "maxLength": 512
      },
      "default": []
    }
  },
  "$defs": {
    "name": {
      "type": "string",
      "pattern": "^[A-Za-z0-9_.#-]{1,128}$"
    },
    "file_name": {
      "type": "string",
      "pattern": "^(buffers/[0-9]{4}\\.bin|textures/[0-9]{4}\\.png)$"
    },
    "sha256_hex": {
      "type": "string",
      "pattern": "^[0-9a-f]{64}$"
    },
    "index": {
      "type": "integer",
      "minimum": 0
    },
    "u32": {
      "type": "integer",
      "minimum": 0,
      "maximum": 4294967295
    },
    "finite": {
      "type": "number"
    },
    "vec2": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/finite"
      },
      "minItems": 2,
      "maxItems": 2
    },
    "vec3": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/finite"
      },
      "minItems": 3,
      "maxItems": 3
    },
    "vec6": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/finite"
      },
      "minItems": 6,
      "maxItems": 6
    },
    "quat": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/finite"
      },
      "minItems": 4,
      "maxItems": 4
    },
    "rect_px": {
      "type": "array",
      "items": {
        "$ref": "#/$defs/u32"
      },
      "minItems": 4,
      "maxItems": 4
    },
    "version": {
      "type": "object",
      "required": [
        "major",
        "minor"
      ],
      "properties": {
        "major": {
          "const": 1
        },
        "minor": {
          "type": "integer",
          "minimum": 0
        }
      }
    },
    "conventions": {
      "type": "object",
      "required": [
        "data_convention",
        "raster_origin",
        "quaternion_order"
      ],
      "properties": {
        "data_convention": {
          "const": "eidovra-world-v1"
        },
        "raster_origin": {
          "const": "top-left"
        },
        "quaternion_order": {
          "const": "xyzw"
        }
      }
    },
    "units": {
      "type": "object",
      "required": [
        "length",
        "angle",
        "time_clip",
        "time_frame",
        "pixels_per_metre"
      ],
      "properties": {
        "length": {
          "const": "metre"
        },
        "angle": {
          "const": "radian"
        },
        "time_clip": {
          "const": "microsecond"
        },
        "time_frame": {
          "const": "millisecond"
        },
        "pixels_per_metre": {
          "type": "number",
          "minimum": 1,
          "maximum": 256
        }
      }
    },
    "integrity": {
      "type": "object",
      "required": [
        "digest",
        "required"
      ],
      "properties": {
        "digest": {
          "const": "sha256"
        },
        "required": {
          "const": true
        }
      }
    },
    "buffer": {
      "type": "object",
      "required": [
        "name",
        "file",
        "element",
        "count",
        "sha256",
        "bytes"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "file": {
          "$ref": "#/$defs/file_name"
        },
        "element": {
          "enum": [
            "u8",
            "u16le",
            "i32le",
            "u32le",
            "f32le",
            "f64le",
            "i64le"
          ]
        },
        "count": {
          "type": "integer",
          "minimum": 0
        },
        "sha256": {
          "$ref": "#/$defs/sha256_hex"
        },
        "bytes": {
          "type": "integer",
          "minimum": 0
        }
      }
    },
    "texture": {
      "type": "object",
      "required": [
        "name",
        "file",
        "width",
        "height",
        "colour_space",
        "alpha",
        "sampling",
        "sha256",
        "bytes"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "file": {
          "$ref": "#/$defs/file_name"
        },
        "width": {
          "type": "integer",
          "minimum": 1,
          "maximum": 8192
        },
        "height": {
          "type": "integer",
          "minimum": 1,
          "maximum": 8192
        },
        "colour_space": {
          "enum": [
            "srgb",
            "data",
            "index"
          ]
        },
        "alpha": {
          "const": "straight"
        },
        "sampling": {
          "$ref": "#/$defs/sampling"
        },
        "sha256": {
          "$ref": "#/$defs/sha256_hex"
        },
        "bytes": {
          "type": "integer",
          "minimum": 0
        }
      }
    },
    "sampling": {
      "type": "object",
      "required": [
        "min_filter",
        "mag_filter",
        "mipmaps",
        "wrap",
        "premultiplied"
      ],
      "properties": {
        "min_filter": {
          "const": "nearest"
        },
        "mag_filter": {
          "const": "nearest"
        },
        "mipmaps": {
          "const": false
        },
        "wrap": {
          "const": "clamp"
        },
        "premultiplied": {
          "const": false
        }
      }
    },
    "palette": {
      "type": "object",
      "required": [
        "name",
        "entries"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "entries": {
          "type": "array",
          "minItems": 1,
          "maxItems": 256,
          "items": {
            "type": "array",
            "items": {
              "type": "integer",
              "minimum": 0,
              "maximum": 255
            },
            "minItems": 4,
            "maxItems": 4
          }
        },
        "transparent": {
          "type": "integer",
          "minimum": 0,
          "maximum": 255
        }
      }
    },
    "projection": {
      "type": "object",
      "required": [
        "family",
        "ground_x",
        "ground_z",
        "vertical",
        "pixels_per_metre"
      ],
      "properties": {
        "family": {
          "enum": [
            "front",
            "axonometric"
          ]
        },
        "ground_x": {
          "$ref": "#/$defs/vec2"
        },
        "ground_z": {
          "$ref": "#/$defs/vec2"
        },
        "vertical": {
          "type": "number"
        },
        "pixels_per_metre": {
          "type": "number",
          "minimum": 1,
          "maximum": 256
        }
      }
    },
    "frame": {
      "type": "object",
      "required": [
        "index",
        "duration_ms",
        "rect",
        "trim_offset",
        "source_size"
      ],
      "properties": {
        "index": {
          "$ref": "#/$defs/index"
        },
        "duration_ms": {
          "type": "integer",
          "minimum": 0,
          "maximum": 4294967295
        },
        "texture": {
          "$ref": "#/$defs/index"
        },
        "rect": {
          "$ref": "#/$defs/rect_px"
        },
        "trim_offset": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/u32"
          },
          "minItems": 2,
          "maxItems": 2
        },
        "source_size": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/u32"
          },
          "minItems": 2,
          "maxItems": 2
        },
        "depth": {
          "$ref": "#/$defs/index"
        },
        "normal": {
          "$ref": "#/$defs/index"
        },
        "material": {
          "$ref": "#/$defs/index"
        },
        "mask": {
          "$ref": "#/$defs/index"
        }
      }
    },
    "layer_record": {
      "type": "object",
      "required": [
        "name",
        "z_order",
        "visible",
        "opacity",
        "blend",
        "textures"
      ],
      "properties": {
        "name": {
          "type": "string",
          "maxLength": 128
        },
        "z_order": {
          "$ref": "#/$defs/u32"
        },
        "visible": {
          "type": "boolean"
        },
        "opacity": {
          "type": "integer",
          "minimum": 0,
          "maximum": 255
        },
        "blend": {
          "type": "string",
          "maxLength": 32
        },
        "depth_order": {
          "type": "integer"
        },
        "textures": {
          "type": "array",
          "items": {
            "anyOf": [
              {
                "$ref": "#/$defs/index"
              },
              {
                "type": "null"
              }
            ]
          }
        }
      }
    },
    "sprite": {
      "type": "object",
      "required": [
        "name",
        "canvas",
        "format",
        "pivot_px",
        "frames",
        "tags",
        "layers"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "source_id": {
          "type": "string",
          "maxLength": 64
        },
        "canvas": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/u32"
          },
          "minItems": 2,
          "maxItems": 2
        },
        "format": {
          "enum": [
            "Rgba8",
            "GrayAlpha8",
            "Indexed8"
          ]
        },
        "palette": {
          "$ref": "#/$defs/index"
        },
        "projection": {
          "$ref": "#/$defs/projection"
        },
        "pivot_px": {
          "$ref": "#/$defs/vec2"
        },
        "frames": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/frame"
          }
        },
        "tags": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "name",
              "from",
              "to",
              "direction"
            ],
            "properties": {
              "name": {
                "type": "string",
                "maxLength": 128
              },
              "from": {
                "$ref": "#/$defs/index"
              },
              "to": {
                "$ref": "#/$defs/index"
              },
              "direction": {
                "enum": [
                  "Forward",
                  "Reverse",
                  "PingPong",
                  "PingPongReverse"
                ]
              },
              "repeat": {
                "$ref": "#/$defs/index"
              }
            }
          }
        },
        "layers": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/layer_record"
          }
        },
        "attachments": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "name",
              "origin_px"
            ],
            "properties": {
              "name": {
                "$ref": "#/$defs/name"
              },
              "origin_px": {
                "$ref": "#/$defs/vec2"
              },
              "bone": {
                "$ref": "#/$defs/index"
              }
            }
          }
        },
        "slices": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "name",
              "keys"
            ],
            "properties": {
              "name": {
                "type": "string",
                "maxLength": 128
              },
              "keys": {
                "type": "array",
                "items": {
                  "type": "object",
                  "required": [
                    "frame",
                    "bounds"
                  ],
                  "properties": {
                    "frame": {
                      "$ref": "#/$defs/index"
                    },
                    "bounds": {
                      "$ref": "#/$defs/rect_px"
                    },
                    "pivot_px": {
                      "$ref": "#/$defs/vec2"
                    }
                  }
                }
              }
            }
          }
        }
      }
    },
    "transform": {
      "type": "object",
      "required": [
        "translation",
        "rotation",
        "scale"
      ],
      "properties": {
        "translation": {
          "$ref": "#/$defs/vec3"
        },
        "rotation": {
          "$ref": "#/$defs/quat"
        },
        "scale": {
          "$ref": "#/$defs/vec3"
        }
      }
    },
    "joint_limit": {
      "type": "object",
      "required": [
        "flex",
        "swing",
        "twist"
      ],
      "properties": {
        "flex": {
          "$ref": "#/$defs/vec2"
        },
        "swing": {
          "$ref": "#/$defs/vec2"
        },
        "twist": {
          "$ref": "#/$defs/vec2"
        }
      }
    },
    "bone": {
      "type": "object",
      "required": [
        "name",
        "rest",
        "length_m",
        "limit"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "parent": {
          "$ref": "#/$defs/index"
        },
        "rest": {
          "$ref": "#/$defs/transform"
        },
        "length_m": {
          "type": "number",
          "exclusiveMinimum": 0
        },
        "limit": {
          "$ref": "#/$defs/joint_limit"
        },
        "role": {
          "type": "string",
          "maxLength": 64
        }
      }
    },
    "skeleton": {
      "type": "object",
      "required": [
        "bones",
        "bind"
      ],
      "properties": {
        "bones": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/bone"
          },
          "minItems": 1,
          "maxItems": 1024
        },
        "bind": {
          "$ref": "#/$defs/index"
        }
      }
    },
    "skin": {
      "type": "object",
      "required": [
        "name",
        "joints",
        "inverse_bind"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "joints": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/index"
          },
          "minItems": 1,
          "maxItems": 256
        },
        "inverse_bind": {
          "$ref": "#/$defs/index"
        }
      }
    },
    "mesh": {
      "type": "object",
      "required": [
        "name",
        "part",
        "material",
        "vertex_count",
        "triangle_count",
        "positions",
        "indices"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "part": {
          "type": "string",
          "maxLength": 128
        },
        "skin": {
          "$ref": "#/$defs/index"
        },
        "attached_bone": {
          "$ref": "#/$defs/index"
        },
        "vertex_count": {
          "type": "integer",
          "minimum": 0,
          "maximum": 1048576
        },
        "triangle_count": {
          "type": "integer",
          "minimum": 0,
          "maximum": 2097152
        },
        "positions": {
          "$ref": "#/$defs/index"
        },
        "indices": {
          "$ref": "#/$defs/index"
        },
        "uv": {
          "$ref": "#/$defs/index"
        },
        "joints": {
          "$ref": "#/$defs/index"
        },
        "weights": {
          "$ref": "#/$defs/index"
        },
        "texture": {
          "$ref": "#/$defs/index"
        },
        "material": {
          "type": "integer",
          "minimum": 0,
          "maximum": 4095
        }
      }
    },
    "socket": {
      "type": "object",
      "required": [
        "name",
        "bone",
        "local"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "bone": {
          "$ref": "#/$defs/index"
        },
        "local": {
          "$ref": "#/$defs/transform"
        }
      }
    },
    "ik_chain": {
      "type": "object",
      "required": [
        "name",
        "links",
        "target"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "links": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/index"
          },
          "minItems": 2,
          "maxItems": 8
        },
        "target": {
          "type": "object",
          "required": [
            "name",
            "position_m"
          ],
          "properties": {
            "name": {
              "$ref": "#/$defs/name"
            },
            "position_m": {
              "$ref": "#/$defs/vec3"
            }
          }
        },
        "pole": {
          "type": "object",
          "required": [
            "position_m"
          ],
          "properties": {
            "position_m": {
              "$ref": "#/$defs/vec3"
            }
          }
        },
        "contact": {
          "type": "object",
          "required": [
            "normal",
            "radius_m"
          ],
          "properties": {
            "normal": {
              "$ref": "#/$defs/vec3"
            },
            "radius_m": {
              "type": "number",
              "exclusiveMinimum": 0
            }
          }
        }
      }
    },
    "collider": {
      "oneOf": [
        {
          "type": "object",
          "required": [
            "kind",
            "center_m",
            "radius_m"
          ],
          "properties": {
            "kind": {
              "const": "Sphere"
            },
            "center_m": {
              "$ref": "#/$defs/vec3"
            },
            "radius_m": {
              "type": "number",
              "exclusiveMinimum": 0
            }
          }
        },
        {
          "type": "object",
          "required": [
            "kind",
            "a_m",
            "b_m",
            "radius_m"
          ],
          "properties": {
            "kind": {
              "const": "Capsule"
            },
            "a_m": {
              "$ref": "#/$defs/vec3"
            },
            "b_m": {
              "$ref": "#/$defs/vec3"
            },
            "radius_m": {
              "type": "number",
              "exclusiveMinimum": 0
            }
          }
        },
        {
          "type": "object",
          "required": [
            "kind",
            "center_m",
            "rotation",
            "half_extents_m"
          ],
          "properties": {
            "kind": {
              "const": "Box"
            },
            "center_m": {
              "$ref": "#/$defs/vec3"
            },
            "rotation": {
              "$ref": "#/$defs/quat"
            },
            "half_extents_m": {
              "$ref": "#/$defs/vec3"
            }
          }
        },
        {
          "type": "object",
          "required": [
            "kind",
            "nx",
            "nz",
            "cell_m",
            "heights"
          ],
          "properties": {
            "kind": {
              "const": "Heightfield"
            },
            "nx": {
              "$ref": "#/$defs/u32"
            },
            "nz": {
              "$ref": "#/$defs/u32"
            },
            "cell_m": {
              "type": "number",
              "exclusiveMinimum": 0
            },
            "heights": {
              "$ref": "#/$defs/index"
            }
          }
        },
        {
          "type": "object",
          "required": [
            "kind",
            "center_m",
            "rotation",
            "vertices"
          ],
          "properties": {
            "kind": {
              "const": "ConvexHull"
            },
            "center_m": {
              "$ref": "#/$defs/vec3"
            },
            "rotation": {
              "$ref": "#/$defs/quat"
            },
            "vertices": {
              "$ref": "#/$defs/index"
            }
          }
        },
        {
          "type": "object",
          "required": [
            "kind",
            "center_m",
            "rotation",
            "radii_m"
          ],
          "properties": {
            "kind": {
              "const": "Ellipsoid"
            },
            "center_m": {
              "$ref": "#/$defs/vec3"
            },
            "rotation": {
              "$ref": "#/$defs/quat"
            },
            "radii_m": {
              "$ref": "#/$defs/vec3"
            }
          }
        }
      ]
    },
    "constraint": {
      "oneOf": [
        {
          "type": "object",
          "required": [
            "kind",
            "a",
            "b",
            "anchor_m",
            "axis"
          ],
          "properties": {
            "kind": {
              "const": "Hinge"
            },
            "a": {
              "$ref": "#/$defs/index"
            },
            "b": {
              "$ref": "#/$defs/index"
            },
            "anchor_m": {
              "$ref": "#/$defs/vec3"
            },
            "axis": {
              "$ref": "#/$defs/vec3"
            },
            "limit_rad": {
              "$ref": "#/$defs/vec2"
            }
          }
        },
        {
          "type": "object",
          "required": [
            "kind",
            "a",
            "b",
            "anchor_a_m",
            "anchor_b_m",
            "rest_m"
          ],
          "properties": {
            "kind": {
              "const": "Distance"
            },
            "a": {
              "$ref": "#/$defs/index"
            },
            "b": {
              "$ref": "#/$defs/index"
            },
            "rest_m": {
              "type": "number",
              "minimum": 0
            },
            "anchor_a_m": {
              "$ref": "#/$defs/vec3"
            },
            "anchor_b_m": {
              "$ref": "#/$defs/vec3"
            }
          }
        }
      ]
    },
    "physics": {
      "type": "object",
      "required": [
        "bodies",
        "constraints"
      ],
      "properties": {
        "bodies": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "name",
              "mass_kg",
              "kinematic",
              "material",
              "colliders",
              "triggers"
            ],
            "properties": {
              "name": {
                "$ref": "#/$defs/name"
              },
              "bone": {
                "$ref": "#/$defs/index"
              },
              "mass_kg": {
                "type": "number",
                "minimum": 0
              },
              "kinematic": {
                "type": "boolean"
              },
              "material": {
                "type": "object",
                "required": [
                  "friction",
                  "restitution",
                  "density_kg_m3"
                ],
                "properties": {
                  "friction": {
                    "type": "number",
                    "minimum": 0
                  },
                  "restitution": {
                    "type": "number",
                    "minimum": 0
                  },
                  "density_kg_m3": {
                    "type": "number",
                    "minimum": 0
                  }
                }
              },
              "colliders": {
                "type": "array",
                "items": {
                  "$ref": "#/$defs/collider"
                }
              },
              "triggers": {
                "type": "array",
                "items": {
                  "$ref": "#/$defs/collider"
                }
              }
            }
          }
        },
        "constraints": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/constraint"
          }
        }
      }
    },
    "asset": {
      "type": "object",
      "required": [
        "name",
        "sprites",
        "skins",
        "meshes",
        "sockets",
        "ik",
        "materials"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "source_id": {
          "type": "string",
          "maxLength": 64
        },
        "skeleton": {
          "$ref": "#/$defs/skeleton"
        },
        "skins": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/skin"
          }
        },
        "meshes": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/mesh"
          }
        },
        "sockets": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/socket"
          }
        },
        "ik": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/ik_chain"
          }
        },
        "physics": {
          "$ref": "#/$defs/physics"
        },
        "sprites": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/index"
          }
        },
        "materials": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "index",
              "name",
              "colour"
            ],
            "properties": {
              "index": {
                "type": "integer",
                "minimum": 0,
                "maximum": 4095
              },
              "name": {
                "type": "string",
                "maxLength": 128
              },
              "colour": {
                "type": "array",
                "items": {
                  "type": "integer",
                  "minimum": 0,
                  "maximum": 255
                },
                "minItems": 4,
                "maxItems": 4
              }
            }
          }
        }
      }
    },
    "clip": {
      "type": "object",
      "required": [
        "name",
        "duration_us",
        "loop_mode",
        "channels",
        "events"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "source_id": {
          "type": "string",
          "maxLength": 64
        },
        "duration_us": {
          "type": "integer",
          "minimum": 1
        },
        "loop_mode": {
          "enum": [
            "Once",
            "Loop",
            "PingPong"
          ]
        },
        "asset": {
          "$ref": "#/$defs/index"
        },
        "channels": {
          "type": "array",
          "maxItems": 512,
          "items": {
            "type": "object",
            "required": [
              "target",
              "interpolation",
              "times",
              "values"
            ],
            "properties": {
              "target": {
                "type": "object",
                "required": [
                  "kind"
                ],
                "properties": {
                  "kind": {
                    "enum": [
                      "BoneTranslation",
                      "BoneRotation",
                      "BoneScale",
                      "SpriteFrame",
                      "DeformTrack"
                    ]
                  },
                  "bone": {
                    "$ref": "#/$defs/index"
                  },
                  "mesh": {
                    "$ref": "#/$defs/index"
                  },
                  "sprite": {
                    "$ref": "#/$defs/index"
                  }
                }
              },
              "interpolation": {
                "enum": [
                  "Step",
                  "Linear",
                  "Bezier"
                ]
              },
              "times": {
                "$ref": "#/$defs/index"
              },
              "values": {
                "$ref": "#/$defs/index"
              },
              "tangents": {
                "$ref": "#/$defs/index"
              }
            }
          }
        },
        "events": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "time_us",
              "name",
              "payload"
            ],
            "properties": {
              "time_us": {
                "type": "integer",
                "minimum": 0
              },
              "name": {
                "type": "string",
                "maxLength": 128
              },
              "payload": {
                "type": "string",
                "maxLength": 512
              }
            }
          }
        }
      }
    },
    "scene": {
      "type": "object",
      "required": [
        "name",
        "partitions",
        "objects"
      ],
      "properties": {
        "name": {
          "$ref": "#/$defs/name"
        },
        "source_id": {
          "type": "string",
          "maxLength": 64
        },
        "partitions": {
          "type": "array",
          "items": {
            "type": "object",
            "required": [
              "name",
              "depth_order"
            ],
            "properties": {
              "name": {
                "$ref": "#/$defs/name"
              },
              "depth_order": {
                "type": "integer"
              }
            }
          }
        },
        "objects": {
          "type": "array",
          "maxItems": 4096,
          "items": {
            "type": "object",
            "required": [
              "name",
              "asset",
              "transform",
              "bounds_m"
            ],
            "properties": {
              "name": {
                "$ref": "#/$defs/name"
              },
              "asset": {
                "$ref": "#/$defs/index"
              },
              "clip": {
                "$ref": "#/$defs/index"
              },
              "transform": {
                "$ref": "#/$defs/transform"
              },
              "partition": {
                "$ref": "#/$defs/index"
              },
              "bounds_m": {
                "$ref": "#/$defs/vec6"
              }
            }
          }
        },
        "terrain": {
          "type": "object",
          "required": [
            "cols",
            "rows",
            "cell_m",
            "origin_m",
            "heights"
          ],
          "properties": {
            "cols": {
              "type": "integer",
              "minimum": 2
            },
            "rows": {
              "type": "integer",
              "minimum": 2
            },
            "cell_m": {
              "$ref": "#/$defs/vec2"
            },
            "origin_m": {
              "$ref": "#/$defs/vec3"
            },
            "heights": {
              "$ref": "#/$defs/index"
            },
            "biomes": {
              "$ref": "#/$defs/index"
            }
          }
        },
        "scatters": {
          "type": "array",
          "maxItems": 1024,
          "items": {
            "type": "object",
            "required": [
              "name",
              "members",
              "count",
              "placements",
              "member_of"
            ],
            "properties": {
              "name": {
                "$ref": "#/$defs/name"
              },
              "source_id": {
                "type": "string",
                "maxLength": 64
              },
              "members": {
                "type": "array",
                "minItems": 1,
                "maxItems": 4096,
                "items": {
                  "type": "object",
                  "required": [
                    "asset",
                    "weight",
                    "footprint_m"
                  ],
                  "properties": {
                    "asset": {
                      "$ref": "#/$defs/index"
                    },
                    "weight": {
                      "type": "number",
                      "exclusiveMinimum": 0
                    },
                    "footprint_m": {
                      "type": "number",
                      "exclusiveMinimum": 0
                    }
                  }
                }
              },
              "count": {
                "type": "integer",
                "minimum": 0,
                "maximum": 1048576
              },
              "placements": {
                "$ref": "#/$defs/index"
              },
              "member_of": {
                "$ref": "#/$defs/index"
              }
            }
          }
        },
        "biomes": {
          "type": "array",
          "maxItems": 65536,
          "items": {
            "type": "object",
            "required": [
              "index",
              "name"
            ],
            "properties": {
              "index": {
                "$ref": "#/$defs/index"
              },
              "name": {
                "$ref": "#/$defs/name"
              }
            }
          }
        }
      }
    }
  }
}
```

## 3. Validation expectations

1. A manifest that validates against section 2 but has a broken reference, wrong digest or non-finite number is rejected by
   the semantic validator of `runtime-format.md` section 10, not by this schema.
2. The schema is checked with a draft 2020-12 validator in conformance (`reference-consumer.md`, TEST-EXP-032).
3. The schema accepts every `erf.json` produced by a compile of the golden corpus and rejects the mutations listed in
   TEST-EXP-034 whose cause is structural.

## 4. Standard references

- JSON Schema draft 2020-12, core and validation vocabularies: https://json-schema.org/specification (`$schema`, `$id`,
  `$defs`, `const`, `enum`, `oneOf`, `anyOf`, `required`, `minItems`, `maxItems`, `pattern`). The core specification
  text was not fetched in full during this authoring pass; the keywords used are those of the 2020-12 vocabulary.
- RFC 8259, The JavaScript Object Notation (JSON) Data Interchange Format.

## 5. Requirements

REQ-EXP-036 (versioning) owns the reader rules; this file's acceptance is in `runtime-format.md`:

- **AC-EXP-036.1** (exhaustive, exact) covers the reader table. The schema is one input of that table.
- **AC-EXP-030.1** covers the file set.

## 6. Test binding

- **TEST-EXP-032** runs the schema over the golden corpus and the mutation set of TEST-EXP-034.
