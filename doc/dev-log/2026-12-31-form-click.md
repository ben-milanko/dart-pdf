# One click between form fields

An outside pointer down commits the inline editor. Its field returns to the
Stack and shifts later children, disposing the pressed recognizer before
pointer up. Moving the field key to the Positioned child lets Flutter keep
that recognizer through the rebuild. Drags still cancel the tap.

The interactive form test pumps a frame between mouse down and up.
