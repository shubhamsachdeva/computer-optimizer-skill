# Computer Optimizer: an AI skill that tunes your PC or Mac properly

An [Agent Skill](https://agentskills.io) for **Claude** and **ChatGPT** that works like a careful, honest PC/Mac technician:

1. **Interviews you** about what you want: gaming, creative work, coding, office/battery, local AI, freeing storage, or "it just feels slow". It also asks how bold to be and what not to touch.
2. **Diagnoses** your machine with a read-only scan covering RAM pressure, GPU and driver, storage and SSD health, startup apps, power, security, stability, and harmful leftovers from old "tweak guides".
3. **Researches your exact hardware online**: latest GPU driver vs. yours, BIOS for your model, known bugs in your OS build.
4. **Proposes a plan** with honest expected impact, risk and undo for every item, and applies only what you approve.
5. **Proves it** with a before/after re-scan, and logs every change so any of it can be undone.

It covers **Windows 10/11** (PowerShell 5.1+) and **macOS 12–27** (Intel and Apple silicon).

## Why it's different from "PC booster" tools

- **Measures first.** "RAM 85% used" isn't a problem; memory *pressure* is. It tells you when the honest fix is hardware (more RAM, an SSD).
- **Evidence-based.** The playbooks were built from current Microsoft/Apple/GPU-vendor docs and independent benchmarks (late 2026).
- **Refuses snake oil**, and undoes it if it's already on your machine: RAM boosters, registry cleaners, disabling the page file, Defender, Windows Update or SIP, TCP "optimizers", bcdedit timer hacks, SSD defrag. See [myths.md](computer-optimizer/references/myths.md).
- **Reversible by design.** Every change previews first, records its previous value in a ledger, and can be undone with one command. On Windows it creates and verifies a System Restore point before system changes.
- **Never deletes your personal files** on its own judgment. Security trade-offs (like Memory Integrity off for ~5–10% more FPS) are explained and left to you.

## Install

Download **`computer-optimizer.zip`** (or `computer-optimizer.skill`) from the [latest release](../../releases/latest).

| App | How to install | What it can do |
|---|---|---|
| **Claude Code** (terminal, IDE, desktop "Code" tab) | Unzip into `~/.claude/skills/` (Windows: `%USERPROFILE%\.claude\skills\`), so you get `.../skills/computer-optimizer/SKILL.md` | Runs the scripts on your machine directly, asking before every change |
| **Claude.ai / Claude desktop chat** | Settings > Capabilities: enable code execution. Then Customize > Skills > + > Upload a skill > the `.zip` | Guide mode: gives you scripts and commands to run, reads the output you paste |
| **ChatGPT (Skills)** | Plugins > Skills > Add > Upload from your computer > the `.zip` (availability depends on plan) | Guide mode |
| **Codex CLI** | Unzip into `~/.agents/skills/` (older builds: `~/.codex/skills/`); run `codex --search` for live research | Runs on your machine directly |
| **ChatGPT without Skills** | Paste [`chatgpt-instructions.md`](chatgpt-instructions.md) into a Custom GPT/Project, then upload `references/` and `scripts/` as knowledge files | Guide mode |

Then just say something like: *"my laptop feels laggy when I game, can you optimize it?"*

## Use the scripts without any AI

```powershell
# Windows (read-only scan; add -Deep for folder sizes)
powershell -NoProfile -ExecutionPolicy Bypass -File .\computer-optimizer\scripts\windows\diagnose.ps1
# List optimizations (each previews unless you add -Apply)
powershell -NoProfile -ExecutionPolicy Bypass -File .\computer-optimizer\scripts\windows\optimize.ps1 -List
```

```bash
# macOS
bash computer-optimizer/scripts/macos/diagnose.sh
bash computer-optimizer/scripts/macos/optimize.sh --list
```

Undo: `undo.ps1 -List` / `bash undo.sh --list`, then undo by id.

## What's inside

```
computer-optimizer/
  SKILL.md                         the workflow the AI follows
  references/
    interview.md                   questions, follow-ups, goal -> action mapping
    windows.md / macos.md          OS playbooks (impact, risk, undo for every item)
    gpu.md                         NVIDIA / AMD / Intel / Apple GPUs, displays, local AI (VRAM)
    myths.md                       what it refuses and why
    live-research.md               what to look up for your exact hardware
    guide-mode.md                  chat-only flow (Claude.ai / ChatGPT)
    report-template.md             before/after report
  scripts/windows/                 diagnose.ps1, optimize.ps1 (~30 actions), undo.ps1, run-elevated.ps1
  scripts/macos/                   diagnose.sh, optimize.sh, undo.sh (stock bash 3.2)
  evals/                           test cases for `claude plugin eval`
```

## Status

- Windows scripts were tested on Windows 11 (diagnostic, preview, apply → undo round-trips, safety refusals).
- macOS scripts are syntax-checked and their ledger/undo logic is tested against mocked system commands. **Feedback from real Mac runs is very welcome**, so please open an issue with your `diagnose.sh` output (redact anything you like).

## Disclaimer

Provided as-is under the [MIT License](LICENSE). The skill previews every change and keeps an undo log, but you're responsible for what you approve. Back up important data before system changes.
