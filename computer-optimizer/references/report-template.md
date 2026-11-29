# Final report template

Keep it short and concrete. The user should be able to read it in two minutes and know exactly what changed and how to
reverse it. Use real numbers from the before/after diagnostics. Write "not measured" rather than estimating after the fact.

```markdown
# Your <PC/Mac> tune-up — <date>

**Goals:** <their answers, e.g. Gaming + General snappiness, Balanced>
**Machine:** <model> · <CPU> · <RAM> · <GPU> · <OS + build>

## Results
| | Before | After |
|---|---|---|
| Free space on C: / Macintosh HD | 38 GB (8%) | 96 GB (20%) |
| Apps launching at sign-in | 14 | 5 |
| RAM in use at idle / committed | 9.8 GB / 14.1 GB | 6.1 GB / 9.0 GB |
| Boot time (last measured) | 74 s | 41 s |
| Display refresh rate | 60 Hz | 165 Hz |
| GPU driver | 552.44 (Jan) | 610.74 (Nov) |
| Findings (high/medium) | 3 / 5 | 0 / 1 |

## What I changed
| Change | Why | Undo |
|---|---|---|
| Disabled 9 startup apps (Spotify, Discord, ...) | Saved ~2 GB RAM at sign-in | ledger 1a2b3c4d... |
| ... | ... | ... |

## What I left alone (and why)
- Memory Integrity: kept ON (you chose Balanced; costs ~5–10% FPS, protects against kernel exploits)
- OneDrive: kept, because you use it for sync

## Worth considering (hardware/one-time)
- <e.g. second 8 GB stick for dual-channel: biggest remaining gain for your iGPU games>

## Keep it fast (monthly, 5 minutes)
- Restart (not shut down) weekly; install updates including optional driver updates
- Check startup apps after installing new software
- Keep 15–20% of the disk free; Storage Sense / Optimized Storage handles the small stuff

## How to undo
- Any single change: `<undo command with -List / --list>` then `<undo with id>`
- Everything system-level: restore point "<name>" (Windows: Start > "Create a restore point" > System Restore)
```

Leave out sections that are empty. If nothing improved on a metric, keep the row and add a one-line explanation.
