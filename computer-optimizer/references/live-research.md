# Live research on the user's exact hardware

The diagnostic tells you *what* the machine is. Research tells you what's *current* for it: the latest driver, a BIOS fix,
a known bug in their OS build, model-specific settings. That's the part a generic checklist can't do. Spend a few
targeted searches, not dozens. Run independent searches in parallel when the tool allows.

## What to research (by research:* id and goal)

| id / trigger | Look up | Use the diagnostic's |
|---|---|---|
| research:gpu-driver | Latest Game Ready/Studio (NVIDIA), Adrenalin (AMD), Arc (Intel) driver for that GPU; release notes for known issues; whether the installed version is old or known-bad | GPU name, driver version/date. NVIDIA: `nvidia-smi` gives the user-facing version (e.g. 610.74); Windows shows the internal one (32.0.16.1074, whose last 5 digits ≈ 610.74) |
| research:bios | Latest BIOS/UEFI + chipset driver for the exact model; changelog items about stability, power, fans or performance | Manufacturer, model, SKU, BIOS version/date |
| research:stability | WHEA/kernel-power/TDR causes for that CPU/GPU combo; e.g. Intel 13th/14th-gen microcode 0x12B+, specific driver regressions | CPU, GPU, event counts |
| research:ram-upgrade / ssd-upgrade | Is RAM soldered? Max RAM, slot count, supported type/speed; M.2 slot type (NVMe/SATA, 2230/2242/2280) | Model, current modules, slots |
| research:native-apps (Mac) | Apple-silicon/Universal versions of listed Intel-only apps | App names |
| OS build issues | "<OS version build> slow / high CPU / known issue"; Microsoft release health / Apple release notes | OS version/build |
| Gaming goal | Optimal settings for *their GPU class* in their named games; whether the game supports DLSS/FSR/XeSS/Reflex/Anti-Lag 2; known stutter fixes | GPU, VRAM, CPU, games from the interview |
| Creative goal | Vendor's recommended hardware/cache settings for their app version (Premiere, Resolve, Blender, Lightroom); GPU acceleration support | GPU, RAM, app names |
| Local AI | Which models fit their VRAM/unified memory at which quant; runner-specific flags for their GPU | VRAM / RAM, runner |
| Laptop model | Vendor control app modes (performance/quiet/battery, MUX, charge limit) for that model; known thermal issues | Model |

## Query patterns that work

- `"<exact GPU name>" latest driver site:nvidia.com` (or amd.com / intel.com)
- `"<laptop model or SKU>" BIOS update changelog`, for example `Lenovo 82JQ BIOS`; prefer the vendor's support page
- `"<OS version> <build>" known issues <symptom>`
- `"<game>" "<GPU>" best settings 2026`
- `"<model>" RAM upgrade max soldered`
- Use the model *number/SKU* from the diagnostic, not just the marketing name. Many names cover several hardware revisions.

## Source quality

1. **Vendor / first-party**: nvidia.com, amd.com, intel.com, support pages of Lenovo/Dell/HP/ASUS/MSI/Acer/Apple, Microsoft Learn/Support,
   Microsoft release health. Use these for versions and downloads.
2. **Reputable testing**: Tom's Hardware, Gamers Nexus, Hardware Unboxed, TechPowerUp, ComputerBase, Digital Foundry, AnandTech archive,
   Ars Technica, Eclectic Light Company (Mac internals), Macworld, 9to5Mac, AppleInsider, Notebookcheck (laptop specifics).
3. **Community with evidence**: vendor forums, r/<model> threads with measurements, GitHub issues for tools. Corroborate first.
4. **Ignore**: "10 tricks to speed up your PC" SEO pages, sites that sell an optimizer, driver-download mirrors, YouTube
   "FPS boost" packs. They're the source of most myths in `myths.md`.

## When a vendor page won't load

Many OEM support sites (Lenovo, HP, Dell) render with JavaScript, so search snippets and fetches often miss the current BIOS
version. Fallbacks, in order:
- The vendor's own updater on the machine: Lenovo Vantage > System Update, MyASUS > Live Update, Dell Command Update,
  HP Support Assistant, MSI Center > Live Update. These are the most reliable way to see model-exact BIOS and driver updates.
- Lenovo PSREF (psref.lenovo.com) for specs (max RAM, slots, M.2 types). The model's spec sheet for other brands.
- Notebookcheck or model-specific forum threads for "latest BIOS version <model>" (corroborate the date).
"Couldn't verify the latest BIOS online. Run the vendor updater to check." is an acceptable, honest result. Don't guess a version.

## Using what you found

- Quote the version and date, and link the official page: "NVIDIA's latest Game Ready driver is X (date). You have Y from
  Z months ago. Release notes mention fixes for <their game>."
- Downloads and installs are **guided steps**. Give the official link and let the user download and install (it needs their OK).
  Driver installs: close games; choose "clean install" only when troubleshooting.
- If research contradicts a playbook default because something changed after late 2026, trust fresh first-party sources and tell the user.
- No web access? Say once that you can't check for the latest versions, and give the user the vendor page to check themselves.
