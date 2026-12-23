# Music beds

Referenced by `AudioService.playMusic('bgm_*.mp3')` from the scripts, plus the
title screen's own theme.

## Title screen theme

Expected at exactly:

```
assets/audio/bgm/the_weight_of_the_tide.mp3
```

(`AssetCatalog.titleTheme`.) Drop the file in at that name — no code change
needed. Until it exists the title screen is silent and logs one line to the
debug console; it does not crash or block.

The name deliberately does not start with `bgm_`: it is addressed by its full
path from `AssetCatalog`, not resolved through the script helper, which routes
unrecognised `.mp3` names to `sfx/`.
