# Seqera AI CLI (`seqera ai`) — Installation & Quickstart

## Overview

**Seqera Co-Scientist** is Seqera’s AI assistant for bioinformatics. Running it via the **Seqera CLI (`seqera ai`)** brings an interactive terminal agent directly into your local repository checkout while connecting to your Seqera Platform workspaces, compute environments, and datasets. Unlike the web panel, the CLI includes interactive execution modes (`build`, `plan`, and `goal`), command approval controls, reusable slash-command skills, and an integrated **Nextflow Language Server Protocol (LSP)** for real-time code diagnostics.

---

## Key Use Cases

* **Pipeline Development & Migration:** Generate Nextflow configurations and `nextflow_schema.json` files, convert WDL or R scripts to Nextflow, discover 1,000+ `nf-core` modules, and navigate Nextflow, Python, and R codebases with live LSP error detection.
* **On-Demand Container Builds:** Provision reproducible **Wave** containers directly from Conda or pip dependencies without writing a `Dockerfile`.
* **Run Execution & Failure Debugging:** Launch, monitor, and troubleshoot Seqera Platform runs with real-time logs and exit-code diagnostics (including automated root-cause analysis via `/debug-seqera-failed-run`).
* **Cloud Data & Workspace Operations:** Browse cloud storage via data-links, manage datasets, generate signed upload/download URLs, and access reference genomes.

---

## Step-by-Step Installation

### Prerequisites
* **OS:** macOS, Linux, or Windows (WSL)
* **Account:** A free or paid [Seqera Platform](https://cloud.seqera.io) account
* **Runtime:** Node.js 18+ *(required only if installing via `npm`)*

### 1. Install the Seqera CLI

**Option A — Official Install Script (Recommended)**
```bash
curl -fsSL [https://ai-api.seqera.io/install](https://ai-api.seqera.io/install) | bash

```

**Option B — Global npm Package**

```bash
npm install -g seqera

```

### 2. Verify the Installation

```bash
seqera --version

```

*(To update later, re-run the install script or execute `npm update -g seqera`.)*

### 3. Authenticate with Seqera Platform

```bash
seqera login

```

This opens your default browser to complete authentication and stores your credentials and active workspace configuration locally. *(For headless or CI environments, authenticate by setting `TOWER_ACCESS_TOKEN` in your environment.)*

### 4. Quickstart Your First Session

Navigate to a pipeline directory and start the agent:

```bash
seqera ai

```

* **One-shot prompt:** `seqera ai "check why my last run failed"`
* **Resume previous session:** `seqera ai -c`
* **Switch modes (`Shift+Tab`):** Toggle between **Build mode** *(default—edits files and runs commands)* and **Plan mode** *(read-only analysis)*.
* **Run built-in skills & goals:** Type `/` to browse slash commands (such as `/debug-seqera-failed-run`), or run `/goal <objective>` for multi-turn iterative tasks.

---

## Installing the Co-Scientist Agent Skill (External Coding Agents)

**Is this a separate installation?** **Yes.** Built-in skills work automatically inside `seqera ai`, but exposing Co-Scientist to external coding agents (such as **Claude Code**, **OpenCode**, **Antigravity**, or other Agent Skills-compatible tools) requires installing the skill bundle separately.

### Prerequisites

The external skill delegates Platform operations to the local CLI, so **Steps 1–3 above (`seqera` installed and authenticated via `seqera login`) must be completed first**.

### Setup Steps

1. **Confirm CLI readiness:** Verify `seqera --version` succeeds and your session is active.
2. **Install the Co-Scientist Skill Bundle:** Follow the [Seqera Coding Agents Documentation](https://docs.seqera.io/platform-cloud/co-scientist/skill-claude-code) to copy or install the Co-Scientist `SKILL.md` package into your coding agent's skill directory:
* **Claude Code (global):** `~/.claude/skills/`
* **Project-local / Cross-agent standard:** `.agents/skills/` (or `.claude/skills/` in your repository root)


3. **Reload Your Agent:** Restart your coding agent session and verify that the Seqera Co-Scientist skill is listed and available to invoke on Nextflow or Seqera Platform tasks.

---

## Reference Links

* [Seqera Co-Scientist Overview](https://docs.seqera.io/platform-cloud/co-scientist)
* [Installation & Updates](https://docs.seqera.io/platform-cloud/co-scientist/installation)
* [Quickstart Guide](https://docs.seqera.io/platform-cloud/co-scientist/quickstart)
* [Coding Agents Skill Setup](https://docs.seqera.io/platform-cloud/co-scientist/skill-claude-code)
* [CLI Reference](https://www.google.com/search?q=https%3A%2F%2Fdocs.seqera.io%2Fplatform-cloud%2Fco-scientist%2Freference%2Fcli)
