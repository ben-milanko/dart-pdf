# ZapfDingbats check marks

Canvas now tries the package-qualified DejaVu Sans after the host symbol
face. The Canvas2D worker has its own font set, so it loads DejaVuSans.ttf
for symbol runs too. With no explicit widths or embedded program, the two
ticks use their ZapfDingbats advances. Half an em squeezed the mark left.

The symbol font test measures the ink in a 16 pt box and compares it with
an unassigned character rendered through the same device.
