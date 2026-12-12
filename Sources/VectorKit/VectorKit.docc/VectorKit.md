# ``VectorKit``

Convert SVG to vector PDF and PNG without WebKit.

## Overview

Engine packages produce SVG. ``VectorRenderer`` turns it into a one-page vector
PDF with searchable text, or into a PNG, on any thread and in milliseconds.
Text uses the fonts of a ``VectorFontSet``; ``VectorFontSet/system`` takes them
from CoreText. For SVG rendered in a web view with HTML labels, load
``SVGFlattener/script`` into the page first.

The SVG is treated as untrusted: DTDs are rejected, sizes are limited, and
images only draw embedded raster data.

## Topics

### Rendering

- ``VectorRenderer``
- ``VectorPDF``
- ``VectorImage``
- ``VectorKitError``

### Fonts

- ``VectorFontSet``

### WebKit output

- ``SVGFlattener``
