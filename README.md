# AlphaShot™ Camera

```
jpeg_transparentworld
```

A screenshot with the map see-through, saved as a png to `garrysmod/data/alphashot/`.
For making transparent icons, killicons and the like.

Or spawn the AlphaShot™ Camera and click, it's the sandbox camera with zoom and roll.

Pictures are compressed. If compressing would visibly change the picture, it's saved uncompressed instead, with `_RAW` on the end.
`alphashot_raw` always skips compressing, for a much bigger file.

Each shot shows in the bottom right for a few seconds. `alphashot_showcameraroll 0` turns that off.

Want the transparency you're used to, from image search?
`alphashot_temu`, or the AlphaShot™ Camera (from temu), paints it on as a grey and white checkerboard.

## Framing

Every model in view is kept, the map is what gets cut out.
So frame your item against bare map, walls and floors.
Props, static props and the sky behind it come out solid.

## How it works

The view is drawn twice, once with the map painted black, once white.
Where the map shows, the pixel changes, where the item covers it, it doesn't.
How much it changed is how see-through the pixel is.

That makes the edges exact, with no outline of the background left around the item.
