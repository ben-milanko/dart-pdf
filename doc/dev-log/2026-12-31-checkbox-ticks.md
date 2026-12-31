# ZapfDingbats check marks

Canvas now tries the package-qualified DejaVu Sans after the host symbol
face. The Canvas2D worker has its own font set, so it loads DejaVuSans.ttf
for symbol runs too. When a PDF supplies neither widths nor a font
program, use all 202 standard ZapfDingbats advances. The half-em default
squeezed wider marks toward the left.

The pixel test checks the size and position of a tick, cross, circle,
square, diamond and star in a 16 pt box. It compares each mark with an
unassigned character rendered through the same device.
